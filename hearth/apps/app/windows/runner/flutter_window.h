#ifndef RUNNER_FLUTTER_WINDOW_H_
#define RUNNER_FLUTTER_WINDOW_H_

#include <flutter/dart_project.h>
#include <flutter/encodable_value.h>
#include <flutter/flutter_view_controller.h>
#include <flutter/method_channel.h>

#include <memory>

#include "win32_window.h"

// A window that does nothing but host a Flutter view.
class FlutterWindow : public Win32Window {
 public:
  // Creates a new FlutterWindow hosting a Flutter view running |project|.
  explicit FlutterWindow(const flutter::DartProject& project);
  virtual ~FlutterWindow();

 protected:
  // Win32Window:
  bool OnCreate() override;
  void OnDestroy() override;
  LRESULT MessageHandler(HWND window, UINT const message, WPARAM const wparam,
                         LPARAM const lparam) noexcept override;

 private:
  // The project to run.
  flutter::DartProject project_;

  // The Flutter instance hosted by this window.
  std::unique_ptr<flutter::FlutterViewController> flutter_controller_;

  // cindrly/window (M4 spec §3.2): the app draws its own title bar; this is its whole interface.
  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>> window_channel_;
  void SendWindowState();

  // Our caption strip's height and caption button width in logical pixels (lib/ui/widgets/title_bar.dart).
  static constexpr int kTitleBarHeight = 32;
  static constexpr int kCaptionButtonWidth = 46;
};

#endif  // RUNNER_FLUTTER_WINDOW_H_
