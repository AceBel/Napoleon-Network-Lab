#include <jni.h>
#include "rtc/rtc.hpp"

#include <arpa/inet.h>
#include <netdb.h>
#include <sys/socket.h>
#include <sys/time.h>
#include <unistd.h>

#include <atomic>
#include <chrono>
#include <cstdint>
#include <cstring>
#include <exception>
#include <mutex>
#include <string>
#include <vector>

namespace {

constexpr uint16_t kPort = 39000;
constexpr uint32_t kMaxFrameSize = 1024 * 1024;
constexpr auto kTimeout = std::chrono::seconds(180);

int g_socket = -1;
std::mutex g_sendMutex;

bool sendAll(int socket, const char* data, size_t size) {
    size_t sent = 0;
    while (sent < size) {
        const ssize_t result = send(socket, data + sent, size - sent, 0);
        if (result <= 0) return false;
        sent += static_cast<size_t>(result);
    }
    return true;
}

bool sendFrame(char type, const std::string& payload) {
    if (payload.size() + 1 > kMaxFrameSize) return false;

    std::lock_guard<std::mutex> lock(g_sendMutex);

    const uint32_t length =
        htonl(static_cast<uint32_t>(payload.size() + 1));

    std::string frame;
    frame.reserve(sizeof(length) + 1 + payload.size());
    frame.append(reinterpret_cast<const char*>(&length), sizeof(length));
    frame.push_back(type);
    frame += payload;

    return sendAll(g_socket, frame.data(), frame.size());
}

bool receiveExact(
    int socket,
    char* destination,
    size_t size,
    std::chrono::steady_clock::time_point deadline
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

        if (result == 0) return false;

        if (errno == EINTR || errno == EAGAIN || errno == EWOULDBLOCK) {
            continue;
        }

        return false;
    }

    return true;
}

bool receiveFrame(char& type, std::string& payload) {
    char header[sizeof(uint32_t)]{};

    if (!receiveExact(
            g_socket, header, sizeof(header),
            std::chrono::steady_clock::now() + kTimeout)) {
        return false;
    }

    uint32_t networkLength = 0;
    std::memcpy(&networkLength, header, sizeof(networkLength));
    const uint32_t length = ntohl(networkLength);

    if (length == 0 || length > kMaxFrameSize) return false;

    std::vector<char> body(length);

    if (!receiveExact(
            g_socket, body.data(), body.size(),
            std::chrono::steady_clock::now() + kTimeout)) {
        return false;
    }

    type = body[0];
    payload.assign(body.data() + 1, body.size() - 1);
    return true;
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

    if (lookup != 0) return -1;

    int connectedSocket = -1;

    for (addrinfo* address = addresses;
         address != nullptr;
         address = address->ai_next) {

        const int candidate = socket(
            address->ai_family,
            address->ai_socktype,
            address->ai_protocol);

        if (candidate < 0) continue;

        timeval timeout{};
        timeout.tv_sec = 1;
        setsockopt(
            candidate, SOL_SOCKET, SO_RCVTIMEO,
            &timeout, sizeof(timeout));

        if (connect(
                candidate,
                address->ai_addr,
                address->ai_addrlen) == 0) {
            connectedSocket = candidate;
            break;
        }

        close(candidate);
    }

    freeaddrinfo(addresses);
    return connectedSocket;
}

std::string runLanSmokeTest(const std::string& host) {
    if (host.empty()) return "FAIL: Windows host IP is empty.";

    static std::once_flag loggerFlag;
    std::call_once(loggerFlag, [] {
        rtc::InitLogger(rtc::LogLevel::Warning);
    });

    g_socket = connectToHost(host);

    if (g_socket < 0) {
        return "FAIL: TCP connection to Windows host failed.";
    }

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
            if (state == rtc::PeerConnection::State::Failed ||
                state == rtc::PeerConnection::State::Closed) {
                connectionFailed = true;
            }
        });

    pc->onDataChannel(
        [&](std::shared_ptr<rtc::DataChannel> channel) {
            channel->onMessage(
                [&, channel](rtc::message_variant message) {
                    if (!std::holds_alternative<std::string>(message)) {
                        return;
                    }

                    const auto& text =
                        std::get<std::string>(message);

                    if (text == "ping-from-host") {
                        if (channel->send(
                                std::string("pong-from-client"))) {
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

        if (!receiveFrame(type, payload)) {
            continue;
        }

        try {
            if (type == 'O') {
                if (remoteDescriptionSet) {
                    setError("Received duplicate Offer.");
                    break;
                }

                pc->setRemoteDescription(
                    rtc::Description(
                        payload, rtc::Description::Type::Offer));

                remoteDescriptionSet = true;

                for (const auto& candidate : pendingCandidates) {
                    pc->addRemoteCandidate(
                        rtc::Candidate(candidate));
                }
                pendingCandidates.clear();

                pc->setLocalDescription(
                    rtc::Description::Type::Answer);

            } else if (type == 'C') {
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
