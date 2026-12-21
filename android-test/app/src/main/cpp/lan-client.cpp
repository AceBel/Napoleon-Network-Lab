#include <jni.h>
#include "rtc/rtc.hpp"

#include <android/log.h>

#include <arpa/inet.h>
#include <fcntl.h>
#include <netdb.h>
#include <poll.h>
#include <sys/socket.h>
#include <sys/time.h>
#include <unistd.h>

#include <algorithm>
#include <atomic>
#include <cerrno>
#include <chrono>
#include <cstdint>
#include <cstring>
#include <exception>
#include <mutex>
#include <string>
#include <vector>

namespace {

#define LAN_LOGI(...) __android_log_print(ANDROID_LOG_INFO, "LanClient", __VA_ARGS__)
#define LAN_LOGW(...) __android_log_print(ANDROID_LOG_WARN, "LanClient", __VA_ARGS__)
#define LAN_LOGE(...) __android_log_print(ANDROID_LOG_ERROR, "LanClient", __VA_ARGS__)

constexpr uint16_t kPort = 39000;
constexpr uint32_t kMaxFrameSize = 1024 * 1024;
constexpr auto kTimeout = std::chrono::seconds(180);
constexpr auto kConnectTimeout = std::chrono::seconds(10);

int g_socket = -1;
std::mutex g_sendMutex;

bool sendAll(int socket, const char* data, size_t size) {
    size_t sent = 0;
    while (sent < size) {
        const ssize_t result = send(socket, data + sent, size - sent, MSG_NOSIGNAL);
        if (result < 0 && errno == EINTR) continue;
        if (result <= 0) return false;
        sent += static_cast<size_t>(result);
    }
    return true;
}

bool sendFrame(char type, const std::string& payload) {
    if (payload.size() + 1 > kMaxFrameSize) {
        LAN_LOGE("Refusing oversized signaling frame: type=%c payload=%zu", type, payload.size());
        return false;
    }

    std::lock_guard<std::mutex> lock(g_sendMutex);

    const uint32_t length =
        htonl(static_cast<uint32_t>(payload.size() + 1));

    std::string frame;
    frame.reserve(sizeof(length) + 1 + payload.size());
    frame.append(reinterpret_cast<const char*>(&length), sizeof(length));
    frame.push_back(type);
    frame += payload;

    const bool sent = sendAll(g_socket, frame.data(), frame.size());
    LAN_LOGI("TCP send frame: type=%c payload=%zu result=%s", type, payload.size(), sent ? "success" : "FAILED");
    return sent;
}

enum class FrameReceiveResult {
    Received,
    Timeout,
    Disconnected,
    Invalid
};

bool receiveExact(
    int socket,
    char* destination,
    size_t size,
    std::chrono::steady_clock::time_point deadline,
    bool& disconnected
) {
    size_t received = 0;

    while (received < size) {
        if (std::chrono::steady_clock::now() >= deadline) return false;

        const ssize_t result =
            recv(socket, destination + received, size - received, 0);

        if (result > 0) {
            received += static_cast<size_t>(result);
            continue;
        }

        if (result == 0) {
            disconnected = true;
            return false;
        }

        if (errno == EINTR || errno == EAGAIN || errno == EWOULDBLOCK) {
            continue;
        }

        disconnected = true;
        return false;
    }

    return true;
}

FrameReceiveResult receiveFrame(
    char& type,
    std::string& payload,
    std::chrono::steady_clock::time_point deadline
) {
    bool disconnected = false;
    char header[sizeof(uint32_t)]{};

    if (!receiveExact(
            g_socket, header, sizeof(header), deadline, disconnected)) {
        return disconnected
            ? FrameReceiveResult::Disconnected
            : FrameReceiveResult::Timeout;
    }

    uint32_t networkLength = 0;
    std::memcpy(&networkLength, header, sizeof(networkLength));
    const uint32_t length = ntohl(networkLength);

    if (length == 0 || length > kMaxFrameSize) {
        return FrameReceiveResult::Invalid;
    }

    std::vector<char> body(length);

    if (!receiveExact(
            g_socket, body.data(), body.size(), deadline, disconnected)) {
        return disconnected
            ? FrameReceiveResult::Disconnected
            : FrameReceiveResult::Timeout;
    }

    type = body[0];
    payload.assign(body.data() + 1, body.size() - 1);
    return FrameReceiveResult::Received;
}

int connectToHost(const std::string& host) {
    addrinfo hints{};
    hints.ai_family = AF_UNSPEC;
    hints.ai_socktype = SOCK_STREAM;
    hints.ai_protocol = IPPROTO_TCP;

    addrinfo* addresses = nullptr;
    const std::string port = std::to_string(kPort);

    const int lookup = getaddrinfo(
        host.c_str(), port.c_str(), &hints, &addresses);

    if (lookup != 0) {
        LAN_LOGE("getaddrinfo failed: host=%s code=%d message=%s", host.c_str(), lookup, gai_strerror(lookup));
        return -1;
    }

    int connectedSocket = -1;
    const auto connectDeadline =
        std::chrono::steady_clock::now() + kConnectTimeout;

    for (addrinfo* address = addresses;
         address != nullptr;
         address = address->ai_next) {

        const int candidate = socket(
            address->ai_family,
            address->ai_socktype,
            address->ai_protocol);

        if (candidate < 0) continue;

        const int originalFlags = fcntl(candidate, F_GETFL, 0);
        if (originalFlags < 0 ||
            fcntl(candidate, F_SETFL, originalFlags | O_NONBLOCK) < 0) {
            LAN_LOGW("Could not enable nonblocking connect: errno=%d", errno);
            close(candidate);
            continue;
        }

        int connectError = 0;
        const int connectResult = connect(
            candidate, address->ai_addr, address->ai_addrlen);

        if (connectResult < 0) {
            connectError = errno;
            if (connectError == EINPROGRESS) {
                while (std::chrono::steady_clock::now() < connectDeadline) {
                    const auto remaining =
                        std::chrono::duration_cast<std::chrono::milliseconds>(
                            connectDeadline - std::chrono::steady_clock::now());
                    const int waitMilliseconds =
                        static_cast<int>(std::max<int64_t>(1, remaining.count()));

                    pollfd descriptor{};
                    descriptor.fd = candidate;
                    descriptor.events = POLLOUT;

                    const int pollResult = poll(&descriptor, 1, waitMilliseconds);
                    if (pollResult < 0 && errno == EINTR) continue;
                    if (pollResult <= 0) {
                        connectError = pollResult == 0 ? ETIMEDOUT : errno;
                        break;
                    }

                    socklen_t errorLength = sizeof(connectError);
                    if (getsockopt(
                            candidate, SOL_SOCKET, SO_ERROR,
                            &connectError, &errorLength) < 0) {
                        connectError = errno;
                    }
                    break;
                }
            }
        }

        if (connectError == 0 &&
            fcntl(candidate, F_SETFL, originalFlags) == 0) {
            timeval timeout{};
            timeout.tv_sec = 1;
            setsockopt(
                candidate, SOL_SOCKET, SO_RCVTIMEO,
                &timeout, sizeof(timeout));
            connectedSocket = candidate;
            LAN_LOGI("TCP connected: host=%s port=%u socket=%d", host.c_str(), kPort, candidate);
            break;
        }

        if (connectError == 0) connectError = errno;
        LAN_LOGW("TCP connect attempt failed: host=%s errno=%d (%s)",
                 host.c_str(), connectError, strerror(connectError));
        close(candidate);

        if (std::chrono::steady_clock::now() >= connectDeadline) break;
    }

    freeaddrinfo(addresses);
    return connectedSocket;
}

std::string runLanSmokeTest(const std::string& host) {
    LAN_LOGI("LAN smoke test starting: host=%s port=%u timeout=%llds", host.c_str(), kPort, static_cast<long long>(kTimeout.count()));
    if (host.empty()) {
        LAN_LOGE("Windows host IP is empty");
        return "FAIL: Windows host IP is empty.";
    }

    static std::once_flag loggerFlag;
    std::call_once(loggerFlag, [] {
        rtc::InitLogger(rtc::LogLevel::Warning);
    });

    g_socket = connectToHost(host);

    if (g_socket < 0) {
        LAN_LOGE("TCP connection to Windows host failed");
        return "FAIL: TCP connection to Windows host failed.";
    }
    LAN_LOGI("TCP signaling socket established");

    auto pc = std::make_shared<rtc::PeerConnection>();

    std::atomic<bool> pongSent{false};
    std::atomic<bool> connectionFailed{false};

    std::mutex errorMutex;
    std::string callbackError;

    auto setError = [&](const std::string& message) {
        std::lock_guard<std::mutex> lock(errorMutex);
        if (callbackError.empty()) callbackError = message;
        connectionFailed = true;
    };

    pc->onLocalDescription(
        [&](rtc::Description description) {
            try {
                LAN_LOGI("Local Answer callback: SDP bytes=%zu", std::string(description).size());
                if (!sendFrame('A', std::string(description))) {
                    setError("Failed to send Answer over TCP.");
                }
            } catch (const std::exception& error) {
                setError(
                    std::string("Answer callback: ") + error.what());
            }
        });

    pc->onLocalCandidate(
        [&](rtc::Candidate candidate) {
            try {
                LAN_LOGI("Local ICE candidate callback: bytes=%zu", std::string(candidate).size());
                if (!sendFrame('C', std::string(candidate))) {
                    setError("Failed to send ICE candidate over TCP.");
                }
            } catch (const std::exception& error) {
                setError(
                    std::string("ICE callback: ") + error.what());
            }
        });

    pc->onStateChange(
        [&](rtc::PeerConnection::State state) {
            LAN_LOGI("PeerConnection state changed: %d", static_cast<int>(state));
            if (state == rtc::PeerConnection::State::Failed ||
                state == rtc::PeerConnection::State::Closed) {
                connectionFailed = true;
            }
        });

    pc->onDataChannel(
        [&](std::shared_ptr<rtc::DataChannel> channel) {
            LAN_LOGI("Remote DataChannel received: label=%s", channel->label().c_str());
            channel->onOpen([&] { LAN_LOGI("DataChannel opened"); });
            channel->onClosed([&] { LAN_LOGW("DataChannel closed"); });
            channel->onMessage(
                [&, channel](rtc::message_variant message) {
                    if (!std::holds_alternative<std::string>(message)) {
                        return;
                    }

                    const auto& text =
                        std::get<std::string>(message);

                    LAN_LOGI("DataChannel message received: bytes=%zu text=%s", text.size(), text.c_str());
                    if (text == "ping-from-host") {
                        if (channel->send(
                                std::string("pong-from-client"))) {
                            LAN_LOGI("pong-from-client sent successfully");
                            pongSent = true;
                        } else {
                            setError(
                                "Failed to send pong through DataChannel.");
                        }
                    }
                });
        });

    bool remoteDescriptionSet = false;
    std::vector<std::string> pendingCandidates;

    const auto deadline =
        std::chrono::steady_clock::now() + kTimeout;

    while (!pongSent && !connectionFailed &&
           std::chrono::steady_clock::now() < deadline) {

        char type = 0;
        std::string payload;

        const FrameReceiveResult receiveResult = receiveFrame(type, payload, deadline);
        if (receiveResult == FrameReceiveResult::Timeout) {
            continue;
        }
        if (receiveResult == FrameReceiveResult::Disconnected) {
            setError("Windows host closed the TCP signaling connection.");
            break;
        }
        if (receiveResult == FrameReceiveResult::Invalid) {
            setError("Received an invalid TCP signaling frame.");
            break;
        }
        LAN_LOGI("TCP receive frame: type=%c payload=%zu", type, payload.size());

        try {
            if (type == 'O') {
                LAN_LOGI("Offer frame received: SDP bytes=%zu", payload.size());
                if (remoteDescriptionSet) {
                    setError("Received duplicate Offer.");
                    break;
                }

                LAN_LOGI("Applying remote Offer");
                pc->setRemoteDescription(
                    rtc::Description(
                        payload, rtc::Description::Type::Offer));

                remoteDescriptionSet = true;
                LAN_LOGI("Remote Offer applied successfully; queued ICE=%zu", pendingCandidates.size());

                for (const auto& candidate : pendingCandidates) {
                    pc->addRemoteCandidate(
                        rtc::Candidate(candidate));
                }
                pendingCandidates.clear();

                LAN_LOGI("Creating local Answer");
                pc->setLocalDescription(
                    rtc::Description::Type::Answer);
                LAN_LOGI("setLocalDescription(Answer) returned");

            } else if (type == 'C') {
                LAN_LOGI("ICE frame received: bytes=%zu", payload.size());
                if (remoteDescriptionSet) {
                    pc->addRemoteCandidate(
                        rtc::Candidate(payload));
                } else {
                    pendingCandidates.push_back(payload);
                }
            } else {
                setError("Received unknown TCP signaling frame.");
                break;
            }
        } catch (const std::exception& error) {
            setError(
                std::string("Signaling error: ") + error.what());
            break;
        }
    }

    const bool success = pongSent;

    std::string result;
    if (success) {
        result =
            "PASS: Windows-Android LAN DataChannel exchange completed.";
    } else {
        std::lock_guard<std::mutex> lock(errorMutex);
        result = callbackError.empty()
            ? "FAIL: LAN DataChannel exchange timed out or disconnected."
            : "FAIL: " + callbackError;
    }

    LAN_LOGI("LAN smoke test finishing: success=%s result=%s", success ? "true" : "false", result.c_str());
    pc->close();
    close(g_socket);
    g_socket = -1;

    return result;
}

} // namespace

extern "C"
JNIEXPORT jstring JNICALL
Java_com_example_webrtctest_MainActivity_nativeRunLanSmokeTest(
    JNIEnv* env,
    jobject /* this */,
    jstring hostAddress
) {
    const char* hostChars = env->GetStringUTFChars(hostAddress, nullptr);
    if (hostChars == nullptr) {
        return env->NewStringUTF("FAIL: Could not read host IP address.");
    }

    const std::string host(hostChars);
    env->ReleaseStringUTFChars(hostAddress, hostChars);

    try {
        const std::string result = runLanSmokeTest(host);
        return env->NewStringUTF(result.c_str());
    } catch (const std::exception& error) {
        if (g_socket >= 0) {
            close(g_socket);
            g_socket = -1;
        }

        const std::string result =
            std::string("FAIL: Native exception: ") + error.what();
        return env->NewStringUTF(result.c_str());
    } catch (...) {
        if (g_socket >= 0) {
            close(g_socket);
            g_socket = -1;
        }
        return env->NewStringUTF("FAIL: Unknown native exception.");
    }
}
