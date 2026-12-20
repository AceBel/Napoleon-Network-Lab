/*
 * Two-process local libdatachannel smoke test.
 * Signaling is exchanged through a temporary directory shared by two
 * independently launched processes. No network signaling service is used.
 */

#include "rtc/rtc.hpp"

#include <atomic>
#include <chrono>
#include <filesystem>
#include <fstream>
#include <functional>
#include <iterator>
#include <iostream>
#include <memory>
#include <mutex>
#include <stdexcept>
#include <string>
#include <thread>
#include <variant>

using namespace std::chrono_literals;
namespace fs = std::filesystem;

namespace {
std::mutex fileMutex;

void writeText(const fs::path &path, const std::string &value) {
    std::lock_guard<std::mutex> lock(fileMutex);
    const auto temporary = path.string() + ".tmp";
    {
        std::ofstream output(temporary, std::ios::binary | std::ios::trunc);
        if (!output)
            throw std::runtime_error("cannot create " + temporary);
        output << value;
    }
    fs::rename(temporary, path);
}

void appendCandidate(const fs::path &path, const std::string &candidate) {
    std::lock_guard<std::mutex> lock(fileMutex);
    std::ofstream output(path, std::ios::binary | std::ios::app);
    if (!output)
        throw std::runtime_error("cannot append " + path.string());
    output << candidate << '\n';
}

bool readText(const fs::path &path, std::string &value) {
    if (!fs::exists(path))
        return false;
    std::ifstream input(path, std::ios::binary);
    if (!input)
        return false;
    value.assign(std::istreambuf_iterator<char>(input), {});
    return !value.empty();
}

void relayCandidates(const fs::path &path, const std::shared_ptr<rtc::PeerConnection> &pc,
                     std::atomic_bool &stop) {
    std::size_t consumed = 0;
    while (!stop.load()) {
        std::ifstream input(path);
        std::string line;
        std::size_t index = 0;
        while (std::getline(input, line)) {
            if (index++ < consumed || line.empty())
                continue;
            try {
                pc->addRemoteCandidate(line);
                std::cout << "[SIGNAL] Remote ICE candidate applied.\n";
            } catch (const std::exception &error) {
                std::cerr << "[SIGNAL ERROR] " << error.what() << '\n';
            }
        }
        consumed = index;
        std::this_thread::sleep_for(50ms);
    }
}
} // namespace

int main(int argc, char **argv) {
    if (argc != 3 || (std::string(argv[1]) != "host" && std::string(argv[1]) != "client")) {
        std::cerr << "Usage: datachannel-process-smoke-test.exe <host|client> <signal-directory>\n";
        return 2;
    }

    const std::string role = argv[1];
    const fs::path directory = fs::absolute(argv[2]);
    fs::create_directories(directory);
    const bool host = role == "host";
    const auto outgoingCandidates = directory / (host ? "host-candidates.txt" : "client-candidates.txt");
    const auto incomingCandidates = directory / (host ? "client-candidates.txt" : "host-candidates.txt");
    const auto outgoingDescription = directory / (host ? "offer.sdp" : "answer.sdp");
    const auto incomingDescription = directory / (host ? "answer.sdp" : "offer.sdp");

    rtc::InitLogger(rtc::LogLevel::Warning);
    auto pc = std::make_shared<rtc::PeerConnection>(rtc::Configuration{});
    std::atomic_bool stopCandidates{false};
    std::atomic_bool done{false};
    std::atomic_bool descriptionApplied{false};

    pc->onLocalDescription([&](rtc::Description description) {
        try {
            writeText(outgoingDescription, std::string(description));
            std::cout << "[SIGNAL] " << (host ? "Offer" : "Answer") << " SDP published.\n";
        } catch (const std::exception &error) {
            std::cerr << "[SIGNAL ERROR] " << error.what() << '\n';
            done = true;
        }
    });

    pc->onLocalCandidate([&](rtc::Candidate candidate) {
        try {
            appendCandidate(outgoingCandidates, std::string(candidate));
        } catch (const std::exception &error) {
            std::cerr << "[SIGNAL ERROR] " << error.what() << '\n';
            done = true;
        }
    });

    pc->onStateChange([&](rtc::PeerConnection::State state) {
        std::cout << '[' << role << "] " << state << '\n';
        if (state == rtc::PeerConnection::State::Failed)
            done = true;
    });

    std::shared_ptr<rtc::DataChannel> channel;
    if (host) {
        channel = pc->createDataChannel("process-smoke-test");
        channel->onOpen([&]() {
            std::cout << "[DATA] Host channel open; sending ping.\n";
            channel->send("ping-from-host");
        });
        channel->onMessage([&](auto message) {
            if (std::holds_alternative<std::string>(message) &&
                std::get<std::string>(message) == "pong-from-client") {
                std::cout << "[HOST RECEIVED] pong-from-client\n";
                done = true;
            }
        });
        pc->setLocalDescription(rtc::Description::Type::Offer);
    } else {
        pc->onDataChannel([&](std::shared_ptr<rtc::DataChannel> remote) {
            channel = remote;
            std::cout << "[DATA] Client received channel: " << remote->label() << '\n';
            remote->onMessage([&, remote](auto message) {
                if (std::holds_alternative<std::string>(message) &&
                    std::get<std::string>(message) == "ping-from-host") {
                    std::cout << "[CLIENT RECEIVED] ping-from-host\n";
                    remote->send("pong-from-client");
                    std::this_thread::sleep_for(300ms);
                    done = true;
                }
            });
        });
    }

    const auto deadline = std::chrono::steady_clock::now() + 30s;
    std::thread candidateThread;
    bool candidateThreadStarted = false;
    bool descriptionSubmitted = false;

    while (!done.load() && std::chrono::steady_clock::now() < deadline) {
        if (!candidateThreadStarted && descriptionApplied.load()) {
            candidateThread = std::thread(relayCandidates, incomingCandidates, pc,
                                          std::ref(stopCandidates));
            candidateThreadStarted = true;
        }

        if (!host && !descriptionSubmitted) {
            std::string offer;
            if (readText(incomingDescription, offer)) {
                try {
                    pc->setRemoteDescription(offer);
                    descriptionApplied = true;
                    descriptionSubmitted = true;
                    std::cout << "[SIGNAL] Offer SDP applied by client.\n";
                    pc->setLocalDescription(rtc::Description::Type::Answer);
                } catch (const std::exception &error) {
                    std::cerr << "[SIGNAL ERROR] applying offer: " << error.what() << '\n';
                    done = true;
                }
            }
        } else if (host && !descriptionSubmitted) {
            std::string answer;
            if (readText(incomingDescription, answer)) {
                try {
                    pc->setRemoteDescription(answer);
                    descriptionApplied = true;
                    descriptionSubmitted = true;
                    std::cout << "[SIGNAL] Answer SDP applied by host.\n";
                } catch (const std::exception &error) {
                    std::cerr << "[SIGNAL ERROR] applying answer: " << error.what() << '\n';
                    done = true;
                }
            }
        }
        std::this_thread::sleep_for(50ms);
    }

    stopCandidates = true;
    if (candidateThreadStarted)
        candidateThread.join();

    const bool passed = host ? done.load() && channel && channel->isOpen()
                             : done.load() && channel && channel->isOpen();
    if (!done.load())
        std::cerr << "FAIL: timed out waiting for process-to-process DataChannel ping/pong.\n";
    else if (passed)
        std::cout << "PASS: separate-process DataChannel exchange completed (" << role << ").\n";

    if (channel)
        channel->close();
    pc->close();
    return passed ? 0 : 1;
}
