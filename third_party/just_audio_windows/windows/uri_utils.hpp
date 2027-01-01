#pragma once

#include <cstddef>
#include <cstdint>
#include <string>

// Encodes literal space characters in a URI string as "%20" so that
// Windows::Foundation::Uri accepts URIs that contain unencoded spaces
// (e.g. local file paths like "file:///C:/My Files/song.mp3").
//
// Already percent-encoded sequences such as "%20" or "%E2%80%99" are never
// modified, because they contain no literal space character.
inline std::string EncodeSpacesInUri(const std::string& uri) {
  std::string encoded;
  // Reserve worst-case capacity (every char is a space → 3 chars each).
  encoded.reserve(uri.length() * 3);
  for (char c : uri) {
    if (c == ' ') {
      encoded += "%20";
    } else {
      encoded += c;
    }
  }
  return encoded;
}

// Returns the numeric value of a hex digit, or -1 if |c| is not a hex digit.
inline int HexDigitValue(char c) {
  if (c >= '0' && c <= '9') return c - '0';
  if (c >= 'a' && c <= 'f') return c - 'a' + 10;
  if (c >= 'A' && c <= 'F') return c - 'A' + 10;
  return -1;
}

// Decodes %XX percent-encoded sequences into raw bytes (typically UTF-8).
// Malformed sequences are kept as-is.
inline std::string PercentDecode(const std::string& input) {
  std::string out;
  out.reserve(input.size());
  for (size_t i = 0; i < input.size(); ++i) {
    if (input[i] == '%' && i + 2 < input.size()) {
      const int hi = HexDigitValue(input[i + 1]);
      const int lo = HexDigitValue(input[i + 2]);
      if (hi >= 0 && lo >= 0) {
        out.push_back(static_cast<char>((hi << 4) | lo));
        i += 2;
        continue;
      }
    }
    out.push_back(input[i]);
  }
  return out;
}

// Converts a file:// URI (percent-encoded UTF-8) to a Windows local path
// (raw UTF-8 bytes, to be widened later with TO_WIDESTRING).
//
// Examples:
//   file:///C:/Users/My%20Files/a.mp3 -> C:\Users\My Files\a.mp3
//   file:///C:/Users/Me/OneDrive/%E6%96%87%E6%A1%A3/a.mp3
//       -> C:\Users\Me\OneDrive\文档\a.mp3
//   file://localhost/C:/a.mp3 -> C:\a.mp3
//   file://server/share/a.mp3 -> \\server\share\a.mp3 (UNC)
inline std::string FileUriToLocalPath(const std::string& uri) {
  std::string path = PercentDecode(uri);
  const std::string kFileDirPrefix = "file://";
  const std::string kFilePrefix = "file:";
  if (path.rfind(kFileDirPrefix, 0) == 0) {
    path = path.substr(kFileDirPrefix.size());
    const size_t slash = path.find('/');
    if (slash == std::string::npos) {
      // file://server — a bare host without a share path.
      if (path.empty() || path == "localhost") return std::string();
      return "\\\\" + path;
    }
    const std::string host = path.substr(0, slash);
    std::string rest = path.substr(slash);
    if (host.empty() || host == "localhost" ||
        (host.size() == 2 && host[1] == ':')) {
      // No host: "file:///C:/..." or "file://localhost/C:/..."
      // or non-standard "file://C:/..."
      path = host.size() == 2 ? host + rest : rest;
    } else {
      // UNC path: \\host\share\...
      for (auto& c : rest) {
        if (c == '/') c = '\\';
      }
      return "\\\\" + host + rest;
    }
  } else if (path.rfind(kFilePrefix, 0) == 0) {
    path = path.substr(kFilePrefix.size());
  } else {
    return std::string();
  }
  // "/C:/..." -> "C:/..."
  if (path.size() >= 3 && path[0] == '/' && path[2] == ':') {
    path = path.substr(1);
  }
  for (auto& c : path) {
    if (c == '/') c = '\\';
  }
  return path;
}

// Decodes standard base64 (padding optional, whitespace ignored, URL-safe
// alphabet not supported). Invalid characters are skipped.
inline std::string DecodeBase64(const std::string& input) {
  auto value = [](unsigned char c) -> int {
    if (c >= 'A' && c <= 'Z') return c - 'A';
    if (c >= 'a' && c <= 'z') return c - 'a' + 26;
    if (c >= '0' && c <= '9') return c - '0' + 52;
    if (c == '+') return 62;
    if (c == '/') return 63;
    return -1;
  };
  std::string out;
  out.reserve(input.size() * 3 / 4);
  uint32_t buffer = 0;
  int bits = -8;
  for (unsigned char c : input) {
    if (c == ' ' || c == '\n' || c == '\r' || c == '\t') continue;
    if (c == '=') break;
    const int v = value(c);
    if (v < 0) continue;
    buffer = ((buffer << 6) + static_cast<uint32_t>(v)) & 0xFFFFFF;
    bits += 6;
    if (bits >= 0) {
      out.push_back(static_cast<char>((buffer >> bits) & 0xFF));
      bits -= 8;
    }
  }
  return out;
}
