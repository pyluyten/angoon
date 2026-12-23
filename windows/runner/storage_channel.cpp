#include "storage_channel.h"

#include <windows.h>
#include <commdlg.h>
#include <dpapi.h>
#include <shlobj.h>

#include <algorithm>
#include <climits>
#include <cstring>
#include <filesystem>
#include <limits>
#include <optional>
#include <string>
#include <system_error>
#include <utility>
#include <variant>
#include <vector>

namespace {

using flutter::EncodableMap;
using flutter::EncodableValue;
using MethodResult = flutter::MethodResult<EncodableValue>;

constexpr std::size_t kMaxIdentitySize = 1024 * 1024;
constexpr char kPublicKeyPrefix[] = "ssh-ed25519 ";

class SecretBytes {
 public:
  explicit SecretBytes(std::vector<uint8_t> bytes) : bytes_(std::move(bytes)) {}
  ~SecretBytes() {
    if (!bytes_.empty()) {
      SecureZeroMemory(bytes_.data(), bytes_.size());
    }
  }

  const std::vector<uint8_t>& bytes() const { return bytes_; }

 private:
  std::vector<uint8_t> bytes_;
};

std::string Win32Error(const std::string& action, DWORD code) {
  return action + " (Windows " + std::to_string(code) + ").";
}

std::optional<std::filesystem::path> AppDataRoot(
    const std::string& repository,
    std::string* error) {
  PWSTR local_app_data = nullptr;
  const HRESULT result =
      SHGetKnownFolderPath(FOLDERID_LocalAppData, KF_FLAG_CREATE, nullptr,
                           &local_app_data);
  if (FAILED(result)) {
    *error = "Impossible d’accéder aux données du compte Windows.";
    return std::nullopt;
  }

  std::filesystem::path root =
      std::filesystem::path(local_app_data) / L"Angoon";
  CoTaskMemFree(local_app_data);
  if (!repository.empty()) {
    root /= L"repositories";
    root /= std::filesystem::path(repository);
  }

  std::error_code filesystem_error;
  std::filesystem::create_directories(root, filesystem_error);
  if (filesystem_error) {
    *error = "Impossible de créer le profil local Angoon.";
    return std::nullopt;
  }
  return root;
}

std::optional<std::filesystem::path> IdentityFile(
    const std::string& repository,
    std::string* error) {
  const auto root = AppDataRoot(repository, error);
  if (!root) {
    return std::nullopt;
  }
  return *root / L"identity.bin";
}

bool ReadBinaryFile(const std::filesystem::path& path,
                    std::vector<uint8_t>* data,
                    bool* exists,
                    std::string* error) {
  HANDLE file = CreateFileW(path.c_str(), GENERIC_READ, FILE_SHARE_READ,
                            nullptr, OPEN_EXISTING, FILE_ATTRIBUTE_NORMAL,
                            nullptr);
  if (file == INVALID_HANDLE_VALUE) {
    const DWORD code = GetLastError();
    if (code == ERROR_FILE_NOT_FOUND || code == ERROR_PATH_NOT_FOUND) {
      *exists = false;
      return true;
    }
    *error = Win32Error("Impossible de lire la clé SSH", code);
    return false;
  }

  LARGE_INTEGER size;
  if (!GetFileSizeEx(file, &size)) {
    const DWORD code = GetLastError();
    CloseHandle(file);
    *error = Win32Error("Impossible de vérifier la taille de la clé SSH", code);
    return false;
  }
  if (size.QuadPart < 0 ||
      size.QuadPart > static_cast<LONGLONG>(kMaxIdentitySize)) {
    CloseHandle(file);
    *error = "Le fichier d’identité SSH est invalide ou trop volumineux.";
    return false;
  }

  data->resize(static_cast<std::size_t>(size.QuadPart));
  std::size_t offset = 0;
  while (offset < data->size()) {
    const DWORD requested =
        static_cast<DWORD>(std::min<std::size_t>(data->size() - offset,
                                                 MAXDWORD));
    DWORD received = 0;
    if (!ReadFile(file, data->data() + offset, requested, &received, nullptr) ||
        received == 0) {
      const DWORD code = GetLastError();
      CloseHandle(file);
      *error = Win32Error("Lecture de la clé SSH interrompue", code);
      return false;
    }
    offset += received;
  }
  CloseHandle(file);
  *exists = true;
  return true;
}

bool WriteAtomic(const std::filesystem::path& destination,
                 const std::vector<uint8_t>& data,
                 std::string* error, bool replace = false) {
  std::filesystem::path temporary = destination;
  temporary += L".tmp.";
  temporary += std::to_wstring(GetCurrentProcessId());
  temporary += L".";
  temporary += std::to_wstring(GetTickCount64());

  HANDLE file = CreateFileW(temporary.c_str(), GENERIC_WRITE, 0, nullptr,
                            CREATE_NEW, FILE_ATTRIBUTE_TEMPORARY, nullptr);
  if (file == INVALID_HANDLE_VALUE) {
    *error = Win32Error("Impossible de créer le fichier temporaire de clé",
                        GetLastError());
    return false;
  }

  std::size_t offset = 0;
  bool success = true;
  DWORD failure = ERROR_SUCCESS;
  while (offset < data.size()) {
    const DWORD requested =
        static_cast<DWORD>(std::min<std::size_t>(data.size() - offset,
                                                 MAXDWORD));
    DWORD written = 0;
    if (!WriteFile(file, data.data() + offset, requested, &written, nullptr) ||
        written == 0) {
      success = false;
      failure = GetLastError();
      break;
    }
    offset += written;
  }
  if (success && !FlushFileBuffers(file)) {
    success = false;
    failure = GetLastError();
  }
  CloseHandle(file);

  if (success &&
      MoveFileExW(temporary.c_str(), destination.c_str(), MOVEFILE_WRITE_THROUGH |
                  (replace ? MOVEFILE_REPLACE_EXISTING : 0))) {
    return true;
  }
  if (success) {
    failure = GetLastError();
  }
  DeleteFileW(temporary.c_str());
  if (failure == ERROR_ALREADY_EXISTS || failure == ERROR_FILE_EXISTS) {
    *error = "Une identité SSH existe déjà.";
  } else {
    *error = Win32Error("Impossible de sauvegarder la clé SSH", failure);
  }
  return false;
}

bool ValidPublicLine(const std::string& public_line) {
  return public_line.rfind(kPublicKeyPrefix, 0) == 0 &&
         public_line.size() <= 4096 &&
         public_line.find_first_of("\r\n") == std::string::npos;
}

std::optional<std::string> PublicLine(const std::vector<uint8_t>& data,
                                      std::string* error) {
  const auto newline = std::find(data.begin(), data.end(), '\n');
  if (newline == data.end()) {
    *error = "Le fichier d’identité SSH est illisible.";
    return std::nullopt;
  }
  const std::string public_line(data.begin(), newline);
  if (!ValidPublicLine(public_line)) {
    *error = "La clé publique SSH enregistrée est invalide.";
    return std::nullopt;
  }
  return public_line;
}

bool Protect(const std::string& public_line,
             const std::vector<uint8_t>& secret,
             std::vector<uint8_t>* encrypted,
             std::string* error) {
  if (secret.empty() || secret.size() > MAXDWORD) {
    *error = "La clé privée SSH est vide ou trop volumineuse.";
    return false;
  }
  DATA_BLOB input{static_cast<DWORD>(secret.size()),
                  const_cast<BYTE*>(secret.data())};
  DATA_BLOB entropy{static_cast<DWORD>(public_line.size()),
                    reinterpret_cast<BYTE*>(
                        const_cast<char*>(public_line.data()))};
  DATA_BLOB output{};
  if (!CryptProtectData(&input, L"Angoon local secret", &entropy, nullptr,
                        nullptr, CRYPTPROTECT_UI_FORBIDDEN, &output)) {
    *error = Win32Error("Le chiffrement DPAPI de la clé SSH a échoué",
                        GetLastError());
    return false;
  }
  encrypted->assign(output.pbData, output.pbData + output.cbData);
  SecureZeroMemory(output.pbData, output.cbData);
  LocalFree(output.pbData);
  return true;
}

bool Unprotect(const std::string& public_line,
               const uint8_t* encrypted_data,
               std::size_t encrypted_size,
               std::vector<uint8_t>* secret,
               std::string* error) {
  if (encrypted_size == 0 || encrypted_size > MAXDWORD) {
    *error = "Le fichier d’identité SSH est incomplet.";
    return false;
  }
  DATA_BLOB input{static_cast<DWORD>(encrypted_size),
                  const_cast<BYTE*>(encrypted_data)};
  DATA_BLOB entropy{static_cast<DWORD>(public_line.size()),
                    reinterpret_cast<BYTE*>(
                        const_cast<char*>(public_line.data()))};
  DATA_BLOB output{};
  LPWSTR description = nullptr;
  if (!CryptUnprotectData(&input, &description, &entropy, nullptr, nullptr,
                          CRYPTPROTECT_UI_FORBIDDEN, &output)) {
    const DWORD code = GetLastError();
    if (description != nullptr) {
      LocalFree(description);
    }
    *error = Win32Error(
        "Impossible de déverrouiller la clé SSH pour ce compte Windows", code);
    return false;
  }
  secret->assign(output.pbData, output.pbData + output.cbData);
  SecureZeroMemory(output.pbData, output.cbData);
  LocalFree(output.pbData);
  if (description != nullptr) {
    LocalFree(description);
  }
  return true;
}

const EncodableValue* Argument(const EncodableMap* arguments,
                               const char* name) {
  if (arguments == nullptr) {
    return nullptr;
  }
  const auto item = arguments->find(EncodableValue(name));
  return item == arguments->end() ? nullptr : &item->second;
}

std::optional<std::wstring> Utf8ToWide(const std::string& value,
                                       std::string* error) {
  if (value.size() > INT_MAX || value.find('\0') != std::string::npos) {
    *error = "Le contenu à partager est invalide ou trop volumineux.";
    return std::nullopt;
  }
  if (value.empty()) {
    return std::wstring();
  }
  const int length = MultiByteToWideChar(
      CP_UTF8, MB_ERR_INVALID_CHARS, value.data(),
      static_cast<int>(value.size()), nullptr, 0);
  if (length == 0) {
    *error = "Le contenu à partager n’est pas un texte UTF-8 valide.";
    return std::nullopt;
  }
  std::wstring result(static_cast<std::size_t>(length), L'\0');
  if (MultiByteToWideChar(CP_UTF8, MB_ERR_INVALID_CHARS, value.data(),
                          static_cast<int>(value.size()), result.data(),
                          length) == 0) {
    *error = "Impossible de convertir le contenu à partager.";
    return std::nullopt;
  }
  return result;
}

bool CopyText(const std::string& text, std::string* error) {
  const auto wide_text = Utf8ToWide(text, error);
  if (!wide_text ||
      wide_text->size() >=
          (std::numeric_limits<SIZE_T>::max() / sizeof(wchar_t)) - 1) {
    if (wide_text) {
      *error = "Le contenu à copier est trop volumineux.";
    }
    return false;
  }
  const SIZE_T bytes = (wide_text->size() + 1) * sizeof(wchar_t);
  HGLOBAL memory = GlobalAlloc(GMEM_MOVEABLE, bytes);
  if (memory == nullptr) {
    *error = Win32Error("Impossible de préparer le texte à copier",
                        GetLastError());
    return false;
  }
  auto* destination = static_cast<wchar_t*>(GlobalLock(memory));
  if (destination == nullptr) {
    const DWORD code = GetLastError();
    GlobalFree(memory);
    *error = Win32Error("Impossible de préparer le texte à copier", code);
    return false;
  }
  std::memcpy(destination, wide_text->data(),
              wide_text->size() * sizeof(wchar_t));
  destination[wide_text->size()] = L'\0';
  GlobalUnlock(memory);

  if (!OpenClipboard(GetActiveWindow())) {
    const DWORD code = GetLastError();
    GlobalFree(memory);
    *error = Win32Error("Impossible d’ouvrir le presse-papiers", code);
    return false;
  }
  bool success = false;
  DWORD failure = ERROR_SUCCESS;
  if (!EmptyClipboard()) {
    failure = GetLastError();
  } else if (SetClipboardData(CF_UNICODETEXT, memory) == nullptr) {
    failure = GetLastError();
  } else {
    success = true;
  }
  CloseClipboard();
  if (!success) {
    GlobalFree(memory);
    *error = Win32Error("Impossible de copier le texte", failure);
  }
  return success;
}

bool SaveMarkdown(const std::string& name,
                  const std::string& markdown,
                  std::string* error) {
  if (name.empty() || name.size() > 255 || name == "." || name == ".." ||
      name.find_first_of("/\\\r\n") != std::string::npos ||
      name.size() < 3 ||
      _stricmp(name.c_str() + name.size() - 3, ".md") != 0) {
    *error = "Le nom du fichier Markdown est invalide.";
    return false;
  }
  const auto wide_name = Utf8ToWide(name, error);
  if (!wide_name) {
    return false;
  }
  std::vector<wchar_t> filename(32768, L'\0');
  if (wide_name->size() >= filename.size()) {
    *error = "Le nom du fichier est trop long.";
    return false;
  }
  std::copy(wide_name->begin(), wide_name->end(), filename.begin());

  OPENFILENAMEW dialog{};
  dialog.lStructSize = static_cast<DWORD>(sizeof(dialog));
  dialog.hwndOwner = GetActiveWindow();
  dialog.lpstrFilter = L"Markdown files (*.md)\0*.md\0All files (*.*)\0*.*\0";
  dialog.lpstrFile = filename.data();
  dialog.nMaxFile = static_cast<DWORD>(filename.size());
  dialog.lpstrDefExt = L"md";
  dialog.Flags =
      OFN_EXPLORER | OFN_PATHMUSTEXIST | OFN_OVERWRITEPROMPT | OFN_NOCHANGEDIR;
  if (!GetSaveFileNameW(&dialog)) {
    if (CommDlgExtendedError() == 0) {
      return true;
    }
    *error = Win32Error("Impossible d’ouvrir la fenêtre d’enregistrement",
                        CommDlgExtendedError());
    return false;
  }

  HANDLE file = CreateFileW(filename.data(), GENERIC_WRITE, 0, nullptr,
                            CREATE_ALWAYS, FILE_ATTRIBUTE_NORMAL, nullptr);
  if (file == INVALID_HANDLE_VALUE) {
    *error = Win32Error("Impossible de créer le fichier Markdown",
                        GetLastError());
    return false;
  }
  std::size_t offset = 0;
  bool success = true;
  DWORD failure = ERROR_SUCCESS;
  while (offset < markdown.size()) {
    const DWORD requested =
        static_cast<DWORD>(std::min<std::size_t>(markdown.size() - offset,
                                                 MAXDWORD));
    DWORD written = 0;
    if (!WriteFile(file, markdown.data() + offset, requested, &written,
                   nullptr) ||
        written == 0) {
      success = false;
      failure = GetLastError();
      break;
    }
    offset += written;
  }
  if (success && !FlushFileBuffers(file)) {
    success = false;
    failure = GetLastError();
  }
  CloseHandle(file);
  if (!success) {
    *error = Win32Error("Impossible d’enregistrer le fichier Markdown",
                        failure);
  }
  return success;
}

std::optional<std::string> RepositoryId(const EncodableMap* arguments,
                                        std::string* error) {
  const auto* value = Argument(arguments, "repository");
  if (value == nullptr || std::holds_alternative<std::monostate>(*value)) {
    return std::string();
  }
  const auto* id = std::get_if<std::string>(value);
  if (id == nullptr || id->empty() || id->size() > 128 ||
      !std::all_of(id->begin(), id->end(), [](char character) {
        return (character >= 'A' && character <= 'Z') ||
               (character >= 'a' && character <= 'z') ||
               (character >= '0' && character <= '9') || character == '_' ||
               character == '-';
      })) {
    *error = "L’identifiant du dépôt est invalide.";
    return std::nullopt;
  }
  return *id;
}

// Prefer the registered PNG format to retain transparency. Windows can
// synthesize CF_BITMAP from DIB clipboard formats used by screenshots.
void ClipboardImage(MethodResult* result) {
  const UINT png = RegisterClipboardFormatW(L"PNG");
  if (!IsClipboardFormatAvailable(png) && !IsClipboardFormatAvailable(CF_BITMAP)) {
    result->Success();
    return;
  }
  if (!OpenClipboard(nullptr)) {
    result->Error("clipboard", "Clipboard busy");
    return;
  }
  std::vector<uint8_t> bytes;
  if (HANDLE data = GetClipboardData(png)) {
    const SIZE_T size = GlobalSize(data);
    if (size && size <= 32 * 1024 * 1024) {
      if (auto* ptr = static_cast<const uint8_t*>(GlobalLock(data))) {
        bytes.assign(ptr, ptr + size);
        GlobalUnlock(data);
      }
    }
  }
  if (!bytes.empty()) {
    CloseClipboard();
    result->Success(EncodableValue(std::move(bytes)));
    return;
  }
  auto bitmap = static_cast<HBITMAP>(GetClipboardData(CF_BITMAP));
  BITMAP info{};
  if (bitmap && GetObjectW(bitmap, sizeof(info), &info) &&
      info.bmWidth > 0 && info.bmHeight > 0 &&
      static_cast<int64_t>(info.bmWidth) * info.bmHeight <= 24000000) {
    BITMAPINFO format{};
    format.bmiHeader.biSize = sizeof(BITMAPINFOHEADER);
    format.bmiHeader.biWidth = info.bmWidth;
    format.bmiHeader.biHeight = -info.bmHeight;
    format.bmiHeader.biPlanes = 1;
    format.bmiHeader.biBitCount = 32;
    bytes.resize(static_cast<size_t>(info.bmWidth) * info.bmHeight * 4);
    HDC dc = GetDC(nullptr);
    if (!dc || GetDIBits(dc, bitmap, 0, static_cast<UINT>(info.bmHeight),
                         bytes.data(), &format, DIB_RGB_COLORS) != info.bmHeight) {
      bytes.clear();
    }
    if (dc) ReleaseDC(nullptr, dc);
  }
  CloseClipboard();
  if (bytes.empty()) {
    result->Error("clipboard", "Cannot read image");
    return;
  }
  for (size_t i = 3; i < bytes.size(); i += 4) bytes[i] = 255;
  EncodableMap image;
  image[EncodableValue("width")] = EncodableValue(static_cast<int>(info.bmWidth));
  image[EncodableValue("height")] = EncodableValue(static_cast<int>(info.bmHeight));
  image[EncodableValue("pixels")] = EncodableValue(std::move(bytes));
  result->Success(EncodableValue(std::move(image)));
}

void HandleMethodCall(
    const flutter::MethodCall<EncodableValue>& call,
    std::unique_ptr<MethodResult> result) {
  std::string error;
  const auto* arguments =
      call.arguments() == nullptr
          ? nullptr
          : std::get_if<EncodableMap>(call.arguments());
  if (call.arguments() != nullptr && arguments == nullptr) {
    result->Error("storage", "Les paramètres de stockage sont invalides.");
    return;
  }
  const auto repository = RepositoryId(arguments, &error);
  if (!repository) {
    result->Error("storage", error);
    return;
  }
  if (call.method_name() == "clipboardImage") {
    ClipboardImage(result.get());
    return;
  }
  if (call.method_name() == "share") {
    const auto* text_value = Argument(arguments, "text");
    const auto* text =
        text_value == nullptr ? nullptr : std::get_if<std::string>(text_value);
    if (text == nullptr) {
      result->Error("share", "Le texte à partager est absent ou invalide.");
      return;
    }
    const auto* file_value = Argument(arguments, "file");
    if (file_value == nullptr || std::holds_alternative<std::monostate>(*file_value)) {
      if (!CopyText(*text, &error)) {
        result->Error("share", error);
        return;
      }
    } else {
      const auto* file = std::get_if<std::string>(file_value);
      if (file == nullptr || !SaveMarkdown(*file, *text, &error)) {
        result->Error("share",
                      error.empty() ? "Le fichier Markdown est invalide."
                                    : error);
        return;
      }
    }
    result->Success();
    return;
  }
  if (call.method_name() == "root") {
    const auto root = AppDataRoot(*repository, &error);
    if (!root) {
      result->Error("storage", error);
      return;
    }
    result->Success(EncodableValue(root->u8string()));
    return;
  }

  const auto path = IdentityFile(*repository, &error);
  if (!path) {
    result->Error("storage", error);
    return;
  }

  const auto& method = call.method_name();
  if (method == "gistSave" || method == "gistRead" || method == "gistForget") {
    const auto file = path->parent_path() / L"gist.bin";
    constexpr char purpose[] = "angoon.gist.v1";
    if (method == "gistForget") {
      if (!DeleteFileW(file.c_str()) && GetLastError() != ERROR_FILE_NOT_FOUND) {
        result->Error("gist", "Could not delete token.");
        return;
      }
      result->Success();
      return;
    }
    std::vector<uint8_t> data;
    if (method == "gistSave") {
      const auto* value = Argument(arguments, "secret");
      const auto* bytes = value ? std::get_if<std::vector<uint8_t>>(value) : nullptr;
      if (!bytes || !Protect(purpose, *bytes, &data, &error) ||
          !WriteAtomic(file, data, &error, true)) {
        result->Error("gist", "Could not save token.");
        return;
      }
      result->Success();
      return;
    }
    bool exists = false;
    std::vector<uint8_t> clear;
    if (!ReadBinaryFile(file, &data, &exists, &error) ||
        (exists && !Unprotect(purpose, data.data(), data.size(), &clear, &error))) {
      result->Error("gist", "Could not read token.");
      return;
    }
    if (!exists) {
      result->Success();
      return;
    }
    EncodableValue response(std::move(clear));
    result->Success(response);
    auto& bytes = std::get<std::vector<uint8_t>>(response);
    SecureZeroMemory(bytes.data(), bytes.size());
    return;
  }

  if (call.method_name() == "public") {
    std::vector<uint8_t> data;
    bool exists = false;
    if (!ReadBinaryFile(*path, &data, &exists, &error)) {
      result->Error("storage", error);
      return;
    }
    if (!exists) {
      result->Success(EncodableValue());
      return;
    }
    const auto public_line = PublicLine(data, &error);
    if (!public_line) {
      result->Error("storage", error);
      return;
    }
    result->Success(EncodableValue(*public_line));
    return;
  }

  if (call.method_name() == "create") {
    const auto* public_value = Argument(arguments, "public");
    const auto* secret_value = Argument(arguments, "secret");
    const auto* public_line =
        public_value == nullptr ? nullptr : std::get_if<std::string>(public_value);
    const auto* secret_bytes =
        secret_value == nullptr
            ? nullptr
            : std::get_if<std::vector<uint8_t>>(secret_value);
    if (public_line == nullptr || secret_bytes == nullptr ||
        !ValidPublicLine(*public_line)) {
      result->Error("storage", "Les paramètres de la clé SSH sont invalides.");
      return;
    }

    std::vector<uint8_t> existing;
    bool exists = false;
    if (!ReadBinaryFile(*path, &existing, &exists, &error)) {
      result->Error("storage", error);
      return;
    }
    if (exists) {
      result->Error("storage", "Une identité SSH existe déjà.");
      return;
    }

    SecretBytes secret(*secret_bytes);
    std::vector<uint8_t> encrypted;
    if (!Protect(*public_line, secret.bytes(), &encrypted, &error)) {
      result->Error("storage", error);
      return;
    }
    std::vector<uint8_t> data(public_line->begin(), public_line->end());
    data.push_back('\n');
    data.insert(data.end(), encrypted.begin(), encrypted.end());
    if (!WriteAtomic(*path, data, &error)) {
      result->Error("storage", error);
      return;
    }
    result->Success();
    return;
  }

  if (call.method_name() == "unlock") {
    std::vector<uint8_t> data;
    bool exists = false;
    if (!ReadBinaryFile(*path, &data, &exists, &error)) {
      result->Error("storage", error);
      return;
    }
    if (!exists) {
      result->Error("storage", "Aucune clé SSH n’est enregistrée.");
      return;
    }
    const auto public_line = PublicLine(data, &error);
    if (!public_line) {
      result->Error("storage", error);
      return;
    }
    const auto newline = std::find(data.begin(), data.end(), '\n');
    const auto ciphertext_offset =
        static_cast<std::size_t>(newline - data.begin()) + 1;
    std::vector<uint8_t> cleartext;
    if (!Unprotect(*public_line, data.data() + ciphertext_offset,
                   data.size() - ciphertext_offset,
                   &cleartext, &error)) {
      result->Error("storage", error);
      return;
    }
    SecretBytes secret(std::move(cleartext));
    EncodableValue response(secret.bytes());
    result->Success(response);
    auto* response_bytes = std::get_if<std::vector<uint8_t>>(&response);
    if (response_bytes != nullptr && !response_bytes->empty()) {
      SecureZeroMemory(response_bytes->data(), response_bytes->size());
    }
    return;
  }

  result->NotImplemented();
}

}  // namespace

WindowsStorageChannel::WindowsStorageChannel(
    flutter::BinaryMessenger* messenger)
    : channel_(messenger, "angoon/storage",
               &flutter::StandardMethodCodec::GetInstance()) {
  channel_.SetMethodCallHandler(HandleMethodCall);
}

WindowsStorageChannel::~WindowsStorageChannel() {
  channel_.SetMethodCallHandler(nullptr);
}
