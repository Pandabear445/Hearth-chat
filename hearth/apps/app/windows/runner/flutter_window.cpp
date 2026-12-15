#include "flutter_window.h"

#include <flutter/standard_method_codec.h>
#include <windowsx.h>

#include <optional>

#include "flutter/generated_plugin_registrant.h"

FlutterWindow::FlutterWindow(const flutter::DartProject& project)
    : project_(project) {}

FlutterWindow::~FlutterWindow() {}

bool FlutterWindow::OnCreate() {
  if (!Win32Window::OnCreate()) {
    return false;
  }

  RECT frame = GetClientArea();

  // The size here must match the window dimensions to avoid unnecessary surface
  // creation / destruction in the startup path.
  flutter_controller_ = std::make_unique<flutter::FlutterViewController>(
      frame.right - frame.left, frame.bottom - frame.top, project_);
  // Ensure that basic setup of the controller was successful.
  if (!flutter_controller_->engine() || !flutter_controller_->view()) {
    return false;
  }
  RegisterPlugins(flutter_controller_->engine());

  window_channel_ = std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
      flutter_controller_->engine()->messenger(), "cindrly/window",
      &flutter::StandardMethodCodec::GetInstance());
  window_channel_->SetMethodCallHandler(
      [this](const flutter::MethodCall<flutter::EncodableValue>& call,
             std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>> result) {
        HWND hwnd = GetHandle();
        const std::string& m = call.method_name();
        if (m == "minimize") {
          ShowWindow(hwnd, SW_MINIMIZE);
        } else if (m == "toggleMaximize") {
          ShowWindow(hwnd, IsZoomed(hwnd) ? SW_RESTORE : SW_MAXIMIZE);
        } else if (m == "close") {
          PostMessage(hwnd, WM_CLOSE, 0, 0);
        } else if (m == "startDrag") {
          // Hand the press to Windows as a caption drag (Aero Snap and shake work as usual).
          ReleaseCapture();
          SendMessage(hwnd, WM_NCLBUTTONDOWN, HTCAPTION, 0);
        } else if (m == "systemTitleBar") {
          result->Success(flutter::EncodableValue(false));  // Linux only
          return;
        } else if (m == "setSystemTitleBar") {
          // Linux only.
        } else {
          result->NotImplemented();
          return;
        }
        result->Success();
      });
  SetChildContent(flutter_controller_->view()->GetNativeWindow());
  // Re-run WM_NCCALCSIZE now that it removes the caption.
  SetWindowPos(GetHandle(), nullptr, 0, 0, 0, 0, SWP_NOMOVE | SWP_NOSIZE | SWP_NOZORDER | SWP_FRAMECHANGED);

  flutter_controller_->engine()->SetNextFrameCallback([&]() {
    this->Show();
  });

  // Flutter can complete the first frame before the "show window" callback is
  // registered. The following call ensures a frame is pending to ensure the
  // window is shown. It is a no-op if the first frame hasn't completed yet.
  flutter_controller_->ForceRedraw();

  return true;
}

void FlutterWindow::SendWindowState() {
  if (!window_channel_) return;
  HWND hwnd = GetHandle();
  flutter::EncodableMap state{
      {flutter::EncodableValue("focused"), flutter::EncodableValue(GetForegroundWindow() == hwnd)},
      {flutter::EncodableValue("maximized"), flutter::EncodableValue(IsZoomed(hwnd) != 0)},
      {flutter::EncodableValue("fullscreen"), flutter::EncodableValue(false)},
  };
  window_channel_->InvokeMethod("state", std::make_unique<flutter::EncodableValue>(state));
}

void FlutterWindow::OnDestroy() {
  window_channel_ = nullptr;
  if (flutter_controller_) {
    flutter_controller_ = nullptr;
  }

  Win32Window::OnDestroy();
}

LRESULT
FlutterWindow::MessageHandler(HWND hwnd, UINT const message,
                              WPARAM const wparam,
                              LPARAM const lparam) noexcept {
  // Give Flutter, including plugins, an opportunity to handle window messages.
  if (flutter_controller_) {
    std::optional<LRESULT> result =
        flutter_controller_->HandleTopLevelWindowProc(hwnd, message, wparam,
                                                      lparam);
    if (result) {
      return *result;
    }
  }

  const UINT dpi = GetDpiForWindow(hwnd);
  const int frame_y = GetSystemMetricsForDpi(SM_CYFRAME, dpi) + GetSystemMetricsForDpi(SM_CXPADDEDBORDER, dpi);
  switch (message) {
    case WM_FONTCHANGE:
      flutter_controller_->engine()->ReloadSystemFonts();
      break;
    case WM_NCCALCSIZE:
      // No system caption: the client area starts at the window's top edge (the left, right and bottom resize
      // borders and the shadow stay). Maximized windows overhang the screen by the frame, so that is taken off.
      if (wparam == TRUE) {
        auto* params = reinterpret_cast<NCCALCSIZE_PARAMS*>(lparam);
        const LONG top = params->rgrc[0].top;
        DefWindowProc(hwnd, message, wparam, lparam);
        params->rgrc[0].top = top + (IsZoomed(hwnd) ? frame_y : 0);
        return 0;
      }
      break;
    case WM_NCHITTEST: {
      LRESULT hit = DefWindowProc(hwnd, message, wparam, lparam);
      if (hit != HTCLIENT) return hit;
      POINT p{GET_X_LPARAM(lparam), GET_Y_LPARAM(lparam)};
      ScreenToClient(hwnd, &p);
      RECT rc;
      GetClientRect(hwnd, &rc);
      const double scale = dpi / 96.0;
      // The top edge resizes (the strip covers where the caption's top border was).
      if (!IsZoomed(hwnd) && p.y < frame_y) return HTTOP;
      // Over our maximize button: Windows 11 shows Snap Layouts for HTMAXBUTTON.
      const int bar = static_cast<int>(kTitleBarHeight * scale);
      const int btn = static_cast<int>(kCaptionButtonWidth * scale);
      if (p.y < bar && p.x >= rc.right - 2 * btn && p.x < rc.right - btn) return HTMAXBUTTON;
      return HTCLIENT;
    }
    // The maximize button is non-client for Snap Layouts, so its click comes here instead of to Flutter.
    case WM_NCLBUTTONDOWN:
      if (wparam == HTMAXBUTTON) return 0;
      break;
    case WM_NCLBUTTONUP:
      if (wparam == HTMAXBUTTON) {
        ShowWindow(hwnd, IsZoomed(hwnd) ? SW_RESTORE : SW_MAXIMIZE);
        return 0;
      }
      break;
    case WM_GETMINMAXINFO: {
      // The Electron app's minimum (M4 spec §3.2).
      auto* info = reinterpret_cast<MINMAXINFO*>(lparam);
      info->ptMinTrackSize.x = MulDiv(900, dpi, 96);
      info->ptMinTrackSize.y = MulDiv(580, dpi, 96);
      return 0;
    }
    case WM_SIZE:
    case WM_ACTIVATE:
      SendWindowState();
      break;
  }

  return Win32Window::MessageHandler(hwnd, message, wparam, lparam);
}
