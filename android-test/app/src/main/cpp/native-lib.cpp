#include <jni.h>

#include "rtc/rtc.hpp"

#include <atomic>
#include <chrono>
#include <exception>
#include <future>
#include <memory>
#include <mutex>
#include <string>
#include <utility>
#include <variant>
#include <vector>

using namespace std::chrono_literals;

namespace {

class CandidateRelay {
public:
    explicit CandidateRelay(std::shared_ptr<rtc::PeerConnection> remote)
        : remote_(std::move(remote)) {}

    void add(rtc::Candidate candidate) {
        std::lock_guard<std::mutex> operationLock(operationMutex_);
        std::shared_ptr<rtc::PeerConnection> remote;

        {
            std::lock_guard<std::mutex> lock(mutex_);

            if (!descriptionSet_) {
                pending_.push_back(std::move(candidate));
                return;
            }

            remote = remote_;
        }

        remote->addRemoteCandidate(std::move(candidate));
    }

    void setDescription(rtc::Description description) {
        std::lock_guard<std::mutex> operationLock(operationMutex_);
        remote_->setRemoteDescription(std::move(description));

        std::vector<rtc::Candidate> pending;

        {
            std::lock_guard<std::mutex> lock(mutex_);
            descriptionSet_ = true;
            pending.swap(pending_);
        }

        for (auto &candidate : pending) {
            remote_->addRemoteCandidate(std::move(candidate));
        }
    }

private:
    std::shared_ptr<rtc::PeerConnection> remote_;
    std::mutex operationMutex_;
    std::mutex mutex_;
    bool descriptionSet_ = false;
    std::vector<rtc::Candidate> pending_;
};

std::string runLocalSmokeTest() {
    static std::once_flag loggerFlag;
    std::call_once(loggerFlag, [] {
        rtc::InitLogger(rtc::LogLevel::Warning);
    });

    auto offerer = std::make_shared<rtc::PeerConnection>();
    auto answerer = std::make_shared<rtc::PeerConnection>();

    CandidateRelay offerToAnswerer(answerer);
    CandidateRelay answerToOfferer(offerer);

    std::promise<std::string> resultPromise;
    auto resultFuture = resultPromise.get_future();
    std::atomic_bool resultSet{false};

    auto finish = [&resultPromise, &resultSet](std::string result) {
        if (!resultSet.exchange(true)) {
            resultPromise.set_value(std::move(result));
        }
    };

    auto reportCallbackError = [&finish](
        const char *operation,
        const std::exception &error
    ) {
        finish(std::string("FAIL: ") + operation + ": " + error.what());
    };

    offerer->onLocalDescription(
        [&offerToAnswerer, &reportCallbackError](rtc::Description description) {
            try {
                offerToAnswerer.setDescription(std::move(description));
            } catch (const std::exception &error) {
                reportCallbackError("applying offer SDP", error);
            }
        }
    );

    answerer->onLocalDescription(
        [&answerToOfferer, &reportCallbackError](rtc::Description description) {
            try {
                answerToOfferer.setDescription(std::move(description));
            } catch (const std::exception &error) {
                reportCallbackError("applying answer SDP", error);
            }
        }
    );

    offerer->onLocalCandidate(
        [&offerToAnswerer, &reportCallbackError](rtc::Candidate candidate) {
            try {
                offerToAnswerer.add(std::move(candidate));
            } catch (const std::exception &error) {
                reportCallbackError("relaying offerer ICE candidate", error);
            }
        }
    );

    answerer->onLocalCandidate(
        [&answerToOfferer, &reportCallbackError](rtc::Candidate candidate) {
            try {
                answerToOfferer.add(std::move(candidate));
            } catch (const std::exception &error) {
                reportCallbackError("relaying answerer ICE candidate", error);
            }
        }
    );

    offerer->onStateChange([&finish](rtc::PeerConnection::State state) {
        if (state == rtc::PeerConnection::State::Failed) {
            finish("FAIL: offerer PeerConnection entered failed state.");
        }
    });

    answerer->onStateChange([&finish](rtc::PeerConnection::State state) {
        if (state == rtc::PeerConnection::State::Failed) {
            finish("FAIL: answerer PeerConnection entered failed state.");
        }
    });

    answerer->onDataChannel([](std::shared_ptr<rtc::DataChannel> channel) {
        channel->onMessage(
            [channel](rtc::message_variant message) {
                if (!std::holds_alternative<std::string>(message)) {
                    return;
                }

                const auto &text = std::get<std::string>(message);

                if (text == "ping-from-offerer") {
                    if (!channel->send(std::string("pong-from-answerer"))) {
                        // The offerer-side timeout will report a failed exchange.
                    }
                }
            }
        );
    });

    auto dataChannel = offerer->createDataChannel("local-smoke-test");

    dataChannel->onOpen([&finish, dataChannel] {
        if (!dataChannel->send(std::string("ping-from-offerer"))) {
            finish("FAIL: could not send ping through DataChannel.");
        }
    });

    dataChannel->onMessage([&finish](rtc::message_variant message) {
        if (!std::holds_alternative<std::string>(message)) {
            return;
        }

        const auto &text = std::get<std::string>(message);

        if (text == "pong-from-answerer") {
            finish("PASS: DataChannel ping/pong completed.");
        }
    });

    if (resultFuture.wait_for(20s) == std::future_status::timeout) {
        finish("FAIL: timed out waiting for DataChannel ping/pong.");
    }

    const auto result = resultFuture.get();

    dataChannel->close();
    offerer->close();
    answerer->close();

    return result;
}

} // namespace

extern "C"
JNIEXPORT jstring JNICALL
Java_com_example_webrtctest_MainActivity_nativeRunLocalSmokeTest(
    JNIEnv *env,
    jobject /* this */
) {
    try {
        const std::string result = runLocalSmokeTest();
        return env->NewStringUTF(result.c_str());
    } catch (const std::exception &error) {
        const std::string result =
            std::string("FAIL: native exception: ") + error.what();
        return env->NewStringUTF(result.c_str());
    } catch (...) {
        return env->NewStringUTF("FAIL: unknown native exception.");
    }
}
