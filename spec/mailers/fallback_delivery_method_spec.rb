require "rails_helper"

RSpec.describe FallbackDeliveryMethod do
  it "paces requests and surfaces a provider Retry-After without logging the body" do
    provider = described_class.new(aws_ses: {}, resend_api_key: "test-key")
    mail = Mail.new(from: "test@example.invalid", to: "recipient@example.invalid", subject: "Test", body: "Test")
    http = instance_double(Net::HTTP)
    allow(Net::HTTP).to receive(:new).and_return(http)
    allow(http).to receive(:use_ssl=)
    allow(http).to receive(:open_timeout=)
    allow(http).to receive(:read_timeout=)
    response = Net::HTTPTooManyRequests.new("1.1", "429", "Too Many Requests")
    response["retry-after"] = "180"
    allow(http).to receive(:request).and_return(response)
    expect(EmailProviderThrottle).to receive(:wait).once
    expect { provider.deliver!(mail) }.to raise_error(described_class::RateLimited) { |e| expect(e.retry_after).to eq(180) }
  end
end
