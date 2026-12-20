#include "rtc/rtc.hpp"

#include <winsock2.h>
#include <ws2tcpip.h>

#include <atomic>
#include <chrono>
#include <cstdint>
#include <cstring>
#include <iostream>
#include <exception>
#include <memory>
#include <mutex>
#include <string>
#include <thread>
#include <vector>
#include <variant>

#pragma comment(lib, "Ws2_32.lib")

namespace {

constexpr uint16_t kPort = 39000;
constexpr uint32_t kMaxFrameSize = 1024 * 1024;
// Allow ample time for a person to switch to Android and press the connect button.
constexpr auto kTimeout = std::chrono::seconds(180);

SOCKET g_client = INVALID_SOCKET;
std::mutex g_sendMutex;

bool sendAll(SOCKET socket, const char* data, size_t size) {
    size_t sent = 0;
    while (sent < size) {
        int result = send(socket, data + sent,
                          static_cast<int>(size - sent), 0);
        if (result <= 0) return false;
        sent += static_cast<size_t>(result);
    }
    return true;
}

bool sendFrame(char type, const std::string& payload) {
    if (payload.size() + 1 > kMaxFrameSize) return false;

    std::lock_guard<std::mutex> lock(g_sendMutex);

    uint32_t length = htonl(static_cast<uint32_t>(payload.size() + 1));
    std::string frame;
    frame.reserve(sizeof(length) + 1 + payload.size());

    frame.append(reinterpret_cast<const char*>(&length), sizeof(length));
    frame.push_back(type);
    frame += payload;

    return sendAll(g_client, frame.data(), frame.size());
}

enum class ReceiveResult {
    Complete,
    Timeout,
    Error
};

// Preserve partial bytes when the socket receive timeout expires.
// socketError is captured here because WSAGetLastError() is thread-local.
ReceiveResult receiveFrame(char& type, std::string& payload, int& socketError) {
    socketError = 0;
    static char header[sizeof(uint32_t)]{};
    static size_t headerReceived = 0;
    static std::vector<char> buffer;
    static size_t bodyReceived = 0;

    while (headerReceived < sizeof(header)) {
        int result = recv(g_client, header + headerReceived,
                          static_cast<int>(sizeof(header) - headerReceived), 0);
        if (result > 0) {
            headerReceived += static_cast<size_t>(result);
            continue;
        }
        if (result == 0) return ReceiveResult::Error;

        socketError = WSAGetLastError();
        if (socketError == WSAETIMEDOUT || socketError == WSAEWOULDBLOCK) {
            return ReceiveResult::Timeout;
        }
        return ReceiveResult::Error;
    }

    if (buffer.empty()) {
        uint32_t networkLength = 0;
        std::memcpy(&networkLength, header, sizeof(networkLength));
        const uint32_t length = ntohl(networkLength);
        if (length == 0 || length > kMaxFrameSize) {
            return ReceiveResult::Error;
        }
        buffer.resize(length);
    }

    while (bodyReceived < buffer.size()) {
        int result = recv(g_client, buffer.data() + bodyReceived,
                          static_cast<int>(buffer.size() - bodyReceived), 0);
        if (result > 0) {
            bodyReceived += static_cast<size_t>(result);
            continue;
        }
        if (result == 0) return ReceiveResult::Error;

        socketError = WSAGetLastError();
        if (socketError == WSAETIMEDOUT || socketError == WSAEWOULDBLOCK) {
            return ReceiveResult::Timeout;
        }
        return ReceiveResult::Error;
    }

    type = buffer[0];
    payload.assign(buffer.data() + 1, buffer.size() - 1);
    headerReceived = 0;
    bodyReceived = 0;
    buffer.clear();
    return ReceiveResult::Complete;
}

SOCKET startServer() {
    SOCKET server = socket(AF_INET, SOCK_STREAM, IPPROTO_TCP);
    if (server == INVALID_SOCKET) return INVALID_SOCKET;

    BOOL reuse = TRUE;
    setsockopt(server, SOL_SOCKET, SO_REUSEADDR,
               reinterpret_cast<const char*>(&reuse), sizeof(reuse));

    sockaddr_in address{};
    address.sin_family = AF_INET;
    address.sin_port = htons(kPort);
    address.sin_addr.s_addr = htonl(INADDR_ANY);

    if (bind(server, reinterpret_cast<sockaddr*>(&address),
             sizeof(address)) == SOCKET_ERROR ||
        listen(server, 1) == SOCKET_ERROR) {
        closesocket(server);
        return INVALID_SOCKET;
    }

    return server;
}

} // namespace

int main() {
    rtc::InitLogger(rtc::LogLevel::Warning);

    WSADATA wsaData{};
    if (WSAStartup(MAKEWORD(2, 2), &wsaData) != 0) {
        std::cerr << "ERROR: WSAStartup failed.\n";
        return 1;
    }

    SOCKET server = startServer();
    if (server == INVALID_SOCKET) {
        std::cerr << "ERROR: TCP server startup failed. WSA error: "
                  << WSAGetLastError() << '\n';
        WSACleanup();
        return 1;
    }

    std::cout << "[TCP] Waiting for Android on port "
              << kPort << "...\n";
    std::cout << "[TCP] Waiting for the Android connection button; "
                 "the 180-second WebRTC timeout starts after TCP connects.\n";

    // Intentionally wait without a short timeout: the user may need time to
    // switch devices and operate the Android app before making the connection.
    g_client = accept(server, nullptr, nullptr);
    const int acceptError = g_client == INVALID_SOCKET ? WSAGetLastError() : 0;
    closesocket(server);

    if (g_client == INVALID_SOCKET) {
        std::cerr << "ERROR: accept failed. WSA error: "
                  << acceptError << '\n';
        WSACleanup();
        return 1;
    }

    std::cout << "[TCP] Android client connected.\n";

    DWORD receiveTimeoutMs = 1000;
    setsockopt(g_client, SOL_SOCKET, SO_RCVTIMEO,
               reinterpret_cast<const char*>(&receiveTimeoutMs),
               sizeof(receiveTimeoutMs));

    auto pc = std::make_shared<rtc::PeerConnection>();
    auto dc = pc->createDataChannel("lan-smoke-test");

    std::atomic<bool> answerReceived{false};
    std::atomic<bool> pongReceived{false};
    std::atomic<bool> connectionFailed{false};
    std::atomic<unsigned int> localDescriptionCallbacks{0};
    std::atomic<unsigned int> localCandidateCallbacks{0};

    std::mutex candidateMutex;
    std::vector<std::string> pendingCandidates;

    pc->onLocalDescription([&](rtc::Description description) {
        const unsigned int callbackNumber = ++localDescriptionCallbacks;
        const std::string sdp = std::string(description);
        std::cout << "[SIGNAL] Local-description callback #"
                  << callbackNumber << " invoked; SDP bytes=" << sdp.size()
                  << ". Sending Offer frame.\n";
        if (!sendFrame('O', sdp)) {
            std::cerr << "[TCP] Failed to send Offer. WSA error: "
                      << WSAGetLastError() << '\n';
        } else {
            std::cout << "[SIGNAL] Offer frame sent.\n";
        }
    });

    pc->onLocalCandidate([&](rtc::Candidate candidate) {
        const unsigned int callbackNumber = ++localCandidateCallbacks;
        const std::string candidateText = std::string(candidate);
        std::cout << "[ICE] Local-candidate callback #"
                  << callbackNumber << " invoked; bytes="
                  << candidateText.size() << ".\n";
        if (!sendFrame('C', candidateText)) {
            std::cerr << "[TCP] Failed to send ICE candidate. WSA error: "
                      << WSAGetLastError() << '\n';
        }
    });

    pc->onStateChange([&](rtc::PeerConnection::State state) {
        std::cout << "[WebRTC] " << state << '\n';
        if (state == rtc::PeerConnection::State::Failed ||
            state == rtc::PeerConnection::State::Closed) {
            connectionFailed = true;
        }
    });

    dc->onOpen([&]() {
        std::cout << "[DATA] DataChannel open. Sending ping.\n";
        if (!dc->send("ping-from-host")) {
            std::cerr << "[DATA] Failed to send ping.\n";
        }
    });

    dc->onMessage([&](auto message) {
        if (std::holds_alternative<std::string>(message)) {
            const auto& text = std::get<std::string>(message);
            std::cout << "[DATA] Received: " << text << '\n';
            if (text == "pong-from-client") {
                pongReceived = true;
            }
        }
    });

    std::cout << "[SIGNAL] Calling setLocalDescription(Offer).\n";
    try {
        pc->setLocalDescription(rtc::Description::Type::Offer);
        std::cout << "[SIGNAL] setLocalDescription(Offer) returned.\n";
    } catch (const std::exception& e) {
        std::cerr << "[ERROR] setLocalDescription(Offer): "
                  << e.what() << '\n';
        connectionFailed = true;
    }

    const auto deadline = std::chrono::steady_clock::now() + kTimeout;

    while (!pongReceived && !connectionFailed &&
           std::chrono::steady_clock::now() < deadline) {
        char type = 0;
        std::string payload;
        int socketError = 0;

        const ReceiveResult receiveResult = receiveFrame(type, payload, socketError);
        if (receiveResult == ReceiveResult::Timeout) {
            continue;
        }
        if (receiveResult == ReceiveResult::Error) {
            if (socketError == 0) {
                std::cerr << "[TCP] Android closed the connection.\n";
            } else {
                std::cerr << "[TCP] Receive failed. WSA error: "
                          << socketError << '\n';
            }
            break;
        }

        std::cout << "[TCP] Received frame type='" << type
                  << "', payload bytes=" << payload.size() << ".\n";

        try {
            if (type == 'A') {
                std::cout << "[SIGNAL] Applying Android Answer.\n";
                pc->setRemoteDescription(
                    rtc::Description(payload, rtc::Description::Type::Answer));
                answerReceived = true;
                std::cout << "[SIGNAL] Answer applied.\n";

                std::lock_guard<std::mutex> lock(candidateMutex);
                for (const auto& candidate : pendingCandidates) {
                    pc->addRemoteCandidate(rtc::Candidate(candidate));
                }
                std::cout << "[ICE] Applied " << pendingCandidates.size()
                          << " queued Android candidate(s).\n";
                pendingCandidates.clear();
            } else if (type == 'C') {
                if (answerReceived) {
                    pc->addRemoteCandidate(rtc::Candidate(payload));
                    std::cout << "[ICE] Android candidate applied.\n";
                } else {
                    std::lock_guard<std::mutex> lock(candidateMutex);
                    pendingCandidates.push_back(payload);
                    std::cout << "[ICE] Android candidate queued; count="
                              << pendingCandidates.size() << ".\n";
                }
            } else {
                std::cerr << "[SIGNAL] Unknown message type: "
                          << type << '\n';
            }
        } catch (const std::exception& e) {
            std::cerr << "[ERROR] Signaling: " << e.what() << '\n';
            connectionFailed = true;
            break;
        }
    }

    if (!pongReceived && !connectionFailed &&
        std::chrono::steady_clock::now() >= deadline) {
        std::cerr << "[TIMEOUT] 180-second WebRTC exchange deadline expired.\n";
    }

    std::cout << "[DIAGNOSTIC] Local-description callbacks="
              << localDescriptionCallbacks.load()
              << ", local-candidate callbacks="
              << localCandidateCallbacks.load()
              << ", Answer received=" << (answerReceived ? "yes" : "no")
              << ", Pong received=" << (pongReceived ? "yes" : "no") << ".\n";

    const bool success = pongReceived;

    if (success) {
        std::cout << "PASS: Windows-Android LAN DataChannel exchange completed.\n";
    } else {
        std::cerr << "FAIL: LAN DataChannel exchange did not complete.\n";
    }

    dc->close();
    pc->close();
    closesocket(g_client);
    g_client = INVALID_SOCKET;
    WSACleanup();

    return success ? 0 : 1;
}