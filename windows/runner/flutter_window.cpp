#include "flutter_window.h"

#include <memory>
#include <optional>
#include <variant>

#include "desktop_multi_window/desktop_multi_window_plugin.h"
#include "flutter/generated_plugin_registrant.h"
#include "utils.h"

namespace {

void RegisterWindowEffectsChannel(flutter::FlutterViewController* controller) {
  HWND view_hwnd = controller->view()->GetNativeWindow();
  HWND top_hwnd = ::GetAncestor(view_hwnd, GA_ROOT);
  if (!top_hwnd) {
    top_hwnd = view_hwnd;
  }
  // 方法处理器由子窗口引擎的 messenger 持有，随引擎销毁自动释放；
  // 通道对象本身无需额外保存，避免子窗口反复创建时累积泄漏。
  flutter::MethodChannel<flutter::EncodableValue> channel(
      controller->engine()->messenger(), "ku_gou_music/window_effects",
      &flutter::StandardMethodCodec::GetInstance());
  channel.SetMethodCallHandler(
      [top_hwnd](const flutter::MethodCall<flutter::EncodableValue>& call,
                 std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>>
                     result) {
        if (call.method_name() == "setColorKeyTransparent") {
          bool enabled = false;
          if (call.arguments() &&
              std::holds_alternative<bool>(*call.arguments())) {
            enabled = std::get<bool>(*call.arguments());
          }
          LONG_PTR ex_style = ::GetWindowLongPtr(top_hwnd, GWL_EXSTYLE);
          if (enabled) {
            ::SetWindowLongPtr(top_hwnd, GWL_EXSTYLE,
                               ex_style | WS_EX_LAYERED);
            ::SetLayeredWindowAttributes(top_hwnd, RGB(0, 0, 0), 255,
                                         LWA_COLORKEY);
          } else {
            ::SetWindowLongPtr(top_hwnd, GWL_EXSTYLE,
                               ex_style & ~WS_EX_LAYERED);
          }
          result->Success(flutter::EncodableValue(true));
        } else if (call.method_name() == "setClickThrough") {
          bool ignore = false;
          if (call.arguments() &&
              std::holds_alternative<bool>(*call.arguments())) {
            ignore = std::get<bool>(*call.arguments());
          }
          LONG_PTR ex_style = ::GetWindowLongPtr(top_hwnd, GWL_EXSTYLE);
          if (ignore) {
            ex_style |= (WS_EX_TRANSPARENT | WS_EX_NOACTIVATE);
          } else {
            ex_style &= ~(WS_EX_TRANSPARENT | WS_EX_NOACTIVATE);
          }
          ::SetWindowLongPtr(top_hwnd, GWL_EXSTYLE, ex_style);
          ::SetWindowPos(top_hwnd, nullptr, 0, 0, 0, 0,
                         SWP_NOMOVE | SWP_NOSIZE | SWP_NOZORDER |
                             SWP_NOACTIVATE | SWP_FRAMECHANGED);
          result->Success(flutter::EncodableValue(true));
        } else if (call.method_name() == "isCursorOverWindow") {
          POINT cursor;
          RECT rect;
          bool over = false;
          if (::GetCursorPos(&cursor) && ::GetWindowRect(top_hwnd, &rect)) {
            over = ::PtInRect(&rect, cursor) != FALSE;
          }
          result->Success(flutter::EncodableValue(over));
        } else {
          result->NotImplemented();
        }
      });
}

}  // namespace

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
  system_channel_ =
      std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
          flutter_controller_->engine()->messenger(), "ku_gou_music/system",
          &flutter::StandardMethodCodec::GetInstance());
  system_channel_->SetMethodCallHandler(
      [](const flutter::MethodCall<flutter::EncodableValue>& call,
         std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>>
             result) {
        if (call.method_name() == "setPreventSleep") {
          bool enabled = false;
          if (call.arguments() &&
              std::holds_alternative<bool>(*call.arguments())) {
            enabled = std::get<bool>(*call.arguments());
          }
          EXECUTION_STATE flags = ES_CONTINUOUS;
          if (enabled) {
            flags |= ES_SYSTEM_REQUIRED | ES_DISPLAY_REQUIRED;
          }
          ::SetThreadExecutionState(flags);
          result->Success(flutter::EncodableValue(true));
        } else {
          result->NotImplemented();
        }
      });
  // 桌面歌词等子窗口各自拥有独立引擎，需要为新窗口注册全部插件
  DesktopMultiWindowSetWindowCreatedCallback([](void* controller) {
    auto* flutter_view_controller =
        reinterpret_cast<flutter::FlutterViewController*>(controller);
    auto* registry = flutter_view_controller->engine();
    RegisterPlugins(registry);
    RegisterWindowEffectsChannel(flutter_view_controller);
  });
  SetChildContent(flutter_controller_->view()->GetNativeWindow());

  const bool start_minimized = IsAppSettingEnabled("startMinimized");
  flutter_controller_->engine()->SetNextFrameCallback([this, start_minimized]() {
    if (!start_minimized) {
      this->Show();
    }
  });

  // Flutter can complete the first frame before the "show window" callback is
  // registered. The following call ensures a frame is pending to ensure the
  // window is shown. It is a no-op if the first frame hasn't completed yet.
  flutter_controller_->ForceRedraw();

  return true;
}

void FlutterWindow::OnDestroy() {
  if (system_channel_) {
    system_channel_->SetMethodCallHandler(nullptr);
    system_channel_.reset();
  }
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

  switch (message) {
    case WM_FONTCHANGE:
      flutter_controller_->engine()->ReloadSystemFonts();
      break;
  }

  return Win32Window::MessageHandler(hwnd, message, wparam, lparam);
}
