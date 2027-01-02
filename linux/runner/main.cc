#include <sys/stat.h>
#include "my_application.h"

int main(int argc, char** argv) {
  umask(0077);  // Local clones and host fingerprints belong to this user.
  // Flatpak can map /etc/localtime to UTC even when the host uses another
  // zone. Read the host's zone rules before Flutter starts, preserving TZ.
  if (g_file_test("/.flatpak-info", G_FILE_TEST_EXISTS) &&
      g_file_test("/run/host/monitor/localtime", G_FILE_TEST_IS_REGULAR)) {
    g_setenv("TZ", ":/run/host/monitor/localtime", FALSE);
  }
  g_autoptr(MyApplication) app = my_application_new();
  return g_application_run(G_APPLICATION(app), argc, argv);
}
