#pragma comment(lib, "windowsapp")

#include "include/just_audio_windows/just_audio_windows_plugin.h"

// This must be included before many other Windows headers.
#include <windows.h>

#include <flutter/method_channel.h>
#include <flutter/plugin_registrar_windows.h>
#include <flutter/standard_method_codec.h>

#include <map>
#include <memory>
#include <sstream>
#include <thread>
#include <vector>

#include <winrt/Windows.Devices.Enumeration.h>
#include <winrt/Windows.Media.Devices.h>

#include "platform_thread.hpp"
#include "player.hpp"

using flutter::EncodableMap;
using flutter::EncodableValue;

namespace {

// static std::unordered_map<std::string, AudioPlayer> players;
std::vector<std::unique_ptr<AudioPlayer>> players_;

// Marshals WinRT event callbacks onto the platform thread. Shared by every
// player, and destroyed after all of them (see ~JustAudioWindowsPlugin) so a
// player can never outlive the dispatcher it posts to.
std::shared_ptr<PlatformThreadDispatcher> dispatcher_;

// 音频输出设备（供 ku_gou_music/audio_output 通道使用）
std::map<std::string, winrt::Windows::Devices::Enumeration::DeviceInformation>
    audio_output_devices_;
std::string preferred_audio_output_id_;

struct AudioOutputEntry {
  std::string id;
  std::string name;
  bool is_default = false;
  winrt::Windows::Devices::Enumeration::DeviceInformation info{nullptr};
};

// WinRT 的异步查询在平台线程（STA）上 .get() 会死锁，
// 统一放到独立的 MTA 线程中同步等待结果。
std::vector<AudioOutputEntry> QueryAudioOutputDevices() {
  std::vector<AudioOutputEntry> entries;
  std::thread worker([&entries]() {
    try {
      winrt::init_apartment(winrt::apartment_type::multi_threaded);
      auto selector =
          winrt::Windows::Media::Devices::MediaDevice::GetAudioRenderSelector();
      auto devices =
          winrt::Windows::Devices::Enumeration::DeviceInformation::FindAllAsync(
              selector)
              .get();
      std::string default_id;
      try {
        default_id = winrt::to_string(
            winrt::Windows::Media::Devices::MediaDevice::
                GetDefaultAudioRenderId(
                    winrt::Windows::Media::Devices::AudioDeviceRole::Default));
      } catch (...) {
      }
      for (const auto& device : devices) {
        AudioOutputEntry entry;
        entry.id = winrt::to_string(device.Id());
        entry.name = winrt::to_string(device.Name());
        entry.is_default = !default_id.empty() && entry.id == default_id;
        entry.info = device;
        entries.push_back(std::move(entry));
      }
    } catch (...) {
    }
  });
  worker.join();
  return entries;
}

std::string QueryDefaultAudioRenderId() {
  std::string id;
  std::thread worker([&id]() {
    try {
      winrt::init_apartment(winrt::apartment_type::multi_threaded);
      id = winrt::to_string(
          winrt::Windows::Media::Devices::MediaDevice::
              GetDefaultAudioRenderId(
                  winrt::Windows::Media::Devices::AudioDeviceRole::Default));
    } catch (...) {
    }
  });
  worker.join();
  return id;
}

winrt::Windows::Devices::Enumeration::DeviceInformation GetAudioDeviceById(
    const std::string& id) {
  winrt::Windows::Devices::Enumeration::DeviceInformation info{nullptr};
  std::thread worker([&info, &id]() {
    try {
      winrt::init_apartment(winrt::apartment_type::multi_threaded);
      info = winrt::Windows::Devices::Enumeration::DeviceInformation::
          CreateFromIdAsync(winrt::to_hstring(id))
              .get();
    } catch (...) {
    }
  });
  worker.join();
  return info;
}

flutter::EncodableList EnumerateAudioOutputDevices() {
  flutter::EncodableList result;
  audio_output_devices_.clear();
  for (auto& entry : QueryAudioOutputDevices()) {
    audio_output_devices_.insert_or_assign(entry.id, entry.info);
    flutter::EncodableMap item;
    item[flutter::EncodableValue("id")] = flutter::EncodableValue(entry.id);
    item[flutter::EncodableValue("name")] =
        flutter::EncodableValue(entry.name);
    item[flutter::EncodableValue("isDefault")] =
        flutter::EncodableValue(entry.is_default);
    result.push_back(flutter::EncodableValue(item));
  }
  return result;
}

bool SetAudioOutputDevice(const std::string& id) {
  if (id.empty()) {
    preferred_audio_output_id_.clear();
    for (auto& player : players_) {
      player->ClearAudioDevice();
    }
    return true;
  }
  winrt::Windows::Devices::Enumeration::DeviceInformation info{nullptr};
  auto it = audio_output_devices_.find(id);
  if (it != audio_output_devices_.end()) {
    info = it->second;
  } else {
    info = GetAudioDeviceById(id);
  }
  if (!info) return false;
  preferred_audio_output_id_ = id;
  for (auto& player : players_) {
    player->SetAudioDevice(info);
  }
  return true;
}

class JustAudioWindowsPlugin : public flutter::Plugin {
 public:
  static void RegisterWithRegistrar(flutter::PluginRegistrarWindows *registrar);

  JustAudioWindowsPlugin();

  virtual ~JustAudioWindowsPlugin();

 private:
  // Called when a method is called on this plugin's channel from Dart.
  void HandleMethodCall(
      const flutter::MethodCall<flutter::EncodableValue> &method_call,
      std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>> result,
      flutter::BinaryMessenger* messenger);
  // Loops through cameras and returns camera
  // with matching camera_id or nullptr.
  AudioPlayer* GetPlayerByPlayerId(std::string id);

  // Disposes camera by camera id.
  void DisposePlayerByPlayerId(std::string id);
};

// static
void JustAudioWindowsPlugin::RegisterWithRegistrar(
    flutter::PluginRegistrarWindows *registrar) {
  auto channel =
      std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
          registrar->messenger(), "com.ryanheise.just_audio.methods",
          &flutter::StandardMethodCodec::GetInstance());

  dispatcher_ = std::make_shared<PlatformThreadDispatcher>();

  auto plugin = std::make_unique<JustAudioWindowsPlugin>();

  channel->SetMethodCallHandler(
      [plugin_pointer = plugin.get(), messenger_pointer = registrar->messenger()](const auto &call, auto result) {
        plugin_pointer->HandleMethodCall(call, std::move(result), std::move(messenger_pointer));
      });

  // 音频输出设备枚举 / 切换通道
  auto audio_output_channel =
      std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
          registrar->messenger(), "ku_gou_music/audio_output",
          &flutter::StandardMethodCodec::GetInstance());
  audio_output_channel->SetMethodCallHandler(
      [](const flutter::MethodCall<flutter::EncodableValue> &call,
         std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>> result) {
        if (call.method_name() == "getAudioOutputDevices") {
          result->Success(
              flutter::EncodableValue(EnumerateAudioOutputDevices()));
        } else if (call.method_name() == "getDefaultAudioOutputDeviceId") {
          std::string id = QueryDefaultAudioRenderId();
          if (id.empty()) {
            result->Success(flutter::EncodableValue());
          } else {
            result->Success(flutter::EncodableValue(id));
          }
        } else if (call.method_name() == "setAudioOutputDevice") {
          std::string id;
          const auto *args =
              std::get_if<flutter::EncodableMap>(call.arguments());
          if (args) {
            const auto *value = ValueOrNull(*args, "id");
            if (value) {
              if (const auto *s = std::get_if<std::string>(value)) {
                id = *s;
              }
            }
          }
          result->Success(
              flutter::EncodableValue(SetAudioOutputDevice(id)));
        } else {
          result->NotImplemented();
        }
      });

  registrar->AddPlugin(std::move(plugin));
}

JustAudioWindowsPlugin::JustAudioWindowsPlugin() {}

JustAudioWindowsPlugin::~JustAudioWindowsPlugin() {
  // players_ has static storage, so without this the players are destroyed at
  // process exit — after the plugin and after the dispatcher they post to. Tear
  // them down here instead, while the dispatcher is still alive, then release it.
  // The plugin is destroyed as the engine shuts down, when the messenger can no
  // longer take calls, so the players must not unregister their channels.
  for (auto& player : players_) {
    player->DisposeForEngineShutdown();
  }
  players_.clear();
  CleanupMaterializedDataUris();
  audio_output_devices_.clear();
  preferred_audio_output_id_.clear();
  dispatcher_.reset();
}

void JustAudioWindowsPlugin::HandleMethodCall(
    const flutter::MethodCall<flutter::EncodableValue> &method_call,
    std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>> result,
    flutter::BinaryMessenger* messenger) {
  const auto* args =std::get_if<flutter::EncodableMap>(method_call.arguments());
  if (args) {
    if (method_call.method_name().compare("init") == 0) {
      const auto* id = std::get_if<std::string>(ValueOrNull(*args, "id"));
      if (!id) {
        return result->Error("argument_error", "id argument missing");
      }
      auto player = std::make_unique<AudioPlayer>(*id, messenger, dispatcher_);
      if (!preferred_audio_output_id_.empty()) {
        auto device_it = audio_output_devices_.find(preferred_audio_output_id_);
        if (device_it != audio_output_devices_.end()) {
          player->SetAudioDevice(device_it->second);
        }
      }
      players_.push_back(std::move(player));
      result->Success();
    } else if (method_call.method_name().compare("disposePlayer") == 0) {
      const auto* id = std::get_if<std::string>(ValueOrNull(*args, "id"));
      if (!id) {
        return result->Error("argument_error", "id argument missing");
      }
      DisposePlayerByPlayerId(*id);
      result->Success(flutter::EncodableMap());
    } else if (method_call.method_name().compare("disposeAllPlayers") == 0) {
      players_.clear();
      result->Success(flutter::EncodableMap());
    } else {
      result->NotImplemented();
    }
  } else {
    result->NotImplemented();
  }
}

AudioPlayer* JustAudioWindowsPlugin::GetPlayerByPlayerId(std::string id) {
  for (auto it = begin(players_); it != end(players_); ++it) {
    if ((*it)->HasPlayerId(id)) {
      return it->get();
    }
  }
  return nullptr;
}

void JustAudioWindowsPlugin::DisposePlayerByPlayerId(std::string id) {
  for (auto it = begin(players_); it != end(players_); ++it) {
    if ((*it)->HasPlayerId(id)) {
      players_.erase(it);
      return;
    }
  }
}

}  // namespace

void JustAudioWindowsPluginRegisterWithRegistrar(
    FlutterDesktopPluginRegistrarRef registrar) {
  JustAudioWindowsPlugin::RegisterWithRegistrar(
      flutter::PluginRegistrarManager::GetInstance()
          ->GetRegistrar<flutter::PluginRegistrarWindows>(registrar));
}
