require "rails_helper"

RSpec.describe WebPushService do
  let(:subscription) { create(:push_subscription) }
  before { allow(described_class).to receive(:configured?).and_return(true) }

  it "retains subscriptions when provider authorization fails" do
    allow(WebPush).to receive(:payload_send).and_raise(WebPush::Unauthorized.allocate)
    expect(described_class.deliver_one(subscription, payload: "{}")).to eq(:configuration_error)
    expect(subscription.reload).to be_persisted
  end

  it "removes expired subscriptions" do
    allow(WebPush).to receive(:payload_send).and_raise(WebPush::ExpiredSubscription.allocate)
    expect(described_class.deliver_one(subscription, payload: "{}")).to eq(:expired)
    expect(PushSubscription.exists?(subscription.id)).to be false
  end

  it "keeps subscriptions after a network timeout" do
    allow(WebPush).to receive(:payload_send).and_raise(Net::ReadTimeout)
    expect(described_class.deliver_one(subscription, payload: "{}")).to eq(:retryable)
    expect(subscription.reload).to be_persisted
  end

  it "never sends to an invalid endpoint already stored in the database" do
    subscription.update_column(:endpoint, "https://127.0.0.1/internal")
    expect(WebPush).not_to receive(:payload_send)
    expect(described_class.deliver_one(subscription, payload: "{}")).to eq(:invalid)
  end
end
