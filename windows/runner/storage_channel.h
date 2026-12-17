#ifndef RUNNER_STORAGE_CHANNEL_H_
#define RUNNER_STORAGE_CHANNEL_H_

#include <flutter/binary_messenger.h>
#include <flutter/method_channel.h>
#include <flutter/standard_method_codec.h>

class WindowsStorageChannel {
 public:
  explicit WindowsStorageChannel(flutter::BinaryMessenger* messenger);
  ~WindowsStorageChannel();

  WindowsStorageChannel(const WindowsStorageChannel&) = delete;
  WindowsStorageChannel& operator=(const WindowsStorageChannel&) = delete;

 private:
  flutter::MethodChannel<flutter::EncodableValue> channel_;
};

#endif  // RUNNER_STORAGE_CHANNEL_H_
