/*
 * Local libdatachannel smoke test.
 *
 * Creates an offerer and answerer PeerConnection in one process, relays SDP
 * and ICE candidates directly, and verifies a DataChannel ping/pong exchange.
 */

#include "rtc/rtc.hpp"

#include <atomic>
#include <chrono>
#include <future>
#include <iostream>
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
		remote_->setRemoteDescription(std::move(description));

		std::vector<rtc::Candidate> pending;
		{
			std::lock_guard<std::mutex> lock(mutex_);
			descriptionSet_ = true;
			pending.swap(pending_);
		}

		for (auto &candidate : pending)
			remote_->addRemoteCandidate(std::move(candidate));
	}

private:
	std::shared_ptr<rtc::PeerConnection> remote_;
	std::mutex mutex_;
	bool descriptionSet_ = false;
	std::vector<rtc::Candidate> pending_;
};

} // namespace

int main() {
	rtc::InitLogger(rtc::LogLevel::Warning);

	rtc::Configuration configuration;
	auto offerer = std::make_shared<rtc::PeerConnection>(configuration);
	auto answerer = std::make_shared<rtc::PeerConnection>(configuration);

	CandidateRelay offerToAnswerer(answerer);
	CandidateRelay answerToOfferer(offerer);

	std::promise<std::string> resultPromise;
	auto resultFuture = resultPromise.get_future();
	std::atomic_bool resultSet{false};
	auto finish = [&](std::string result) {
		if (!resultSet.exchange(true))
			resultPromise.set_value(std::move(result));
	};

	auto reportCallbackError = [&](const char *operation, const std::exception &error) {
		finish(std::string("FAIL: ") + operation + ": " + error.what());
	};

	offerer->onLocalDescription([&](rtc::Description description) {
		try {
			std::cout << "[SIGNAL] Offer SDP relayed automatically.\n";
			offerToAnswerer.setDescription(std::move(description));
		} catch (const std::exception &error) {
			reportCallbackError("applying offer SDP", error);
		}
	});

	answerer->onLocalDescription([&](rtc::Description description) {
		try {
			std::cout << "[SIGNAL] Answer SDP relayed automatically.\n";
			answerToOfferer.setDescription(std::move(description));
		} catch (const std::exception &error) {
			reportCallbackError("applying answer SDP", error);
		}
	});

	offerer->onLocalCandidate([&](rtc::Candidate candidate) {
		try {
			offerToAnswerer.add(std::move(candidate));
		} catch (const std::exception &error) {
			reportCallbackError("relaying offerer ICE candidate", error);
		}
	});

	answerer->onLocalCandidate([&](rtc::Candidate candidate) {
		try {
			answerToOfferer.add(std::move(candidate));
		} catch (const std::exception &error) {
			reportCallbackError("relaying answerer ICE candidate", error);
		}
	});

	offerer->onStateChange([&](rtc::PeerConnection::State state) {
		std::cout << "[OFFERER] " << state << '\n';
		if (state == rtc::PeerConnection::State::Failed)
			finish("FAIL: offerer PeerConnection entered failed state.");
	});

	answerer->onStateChange([&](rtc::PeerConnection::State state) {
		std::cout << "[ANSWERER] " << state << '\n';
		if (state == rtc::PeerConnection::State::Failed)
			finish("FAIL: answerer PeerConnection entered failed state.");
	});

	answerer->onDataChannel([&](std::shared_ptr<rtc::DataChannel> channel) {
		std::cout << "[DATA] Answerer received DataChannel: " << channel->label() << '\n';
		channel->onMessage([channel](auto message) {
			if (!std::holds_alternative<std::string>(message))
				return;

			const auto &text = std::get<std::string>(message);
			std::cout << "[ANSWERER RECEIVED] " << text << '\n';
			if (text == "ping-from-offerer")
				channel->send("pong-from-answerer");
		});
	});

	auto dataChannel = offerer->createDataChannel("local-smoke-test");
	dataChannel->onOpen([&]() {
		std::cout << "[DATA] Offerer DataChannel opened. Sending ping.\n";
		dataChannel->send("ping-from-offerer");
	});
	dataChannel->onMessage([&](auto message) {
		if (!std::holds_alternative<std::string>(message))
			return;

		const auto &text = std::get<std::string>(message);
		std::cout << "[OFFERER RECEIVED] " << text << '\n';
		if (text == "pong-from-answerer")
			finish("PASS: DataChannel ping/pong completed.");
	});

	std::cout << "Running local libdatachannel smoke test (20-second timeout)...\n";
	if (resultFuture.wait_for(20s) == std::future_status::timeout)
		finish("FAIL: timed out waiting for DataChannel ping/pong.");

	const auto result = resultFuture.get();
	std::cout << result << '\n';

	dataChannel->close();
	offerer->close();
	answerer->close();

	return result.rfind("PASS:", 0) == 0 ? 0 : 1;
}
