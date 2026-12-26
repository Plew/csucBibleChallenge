require "rails_helper"

RSpec.describe "PushSubscriptions", type: :request do
  let(:user) { create(:user) }

  describe "POST /push_subscriptions" do
    let(:params) do
      {
        endpoint: "https://fcm.googleapis.com/fcm/send/abc123",
        p256dh_key: "BAXGlZqvjGH7Rp4SC2cdUXm88edhX9Hg3xkSDZFCeWuoQKCCcX66mK88oVzpE20sySgjaI1foHLzlHeHVOruYfI",
        auth_key: "2YYe9ofQOSk865a_qNA71w"
      }
    end

    context "when logged in" do
      before { login_via_session(user) }

      it "creates a push subscription" do
        expect {
          post push_subscriptions_path, params: params, as: :json
        }.to change(PushSubscription, :count).by(1)

        expect(response).to have_http_status(:ok)
      end

      it "keeps the working endpoint when a rotation has invalid keys" do
        post push_subscriptions_path, params: params, as: :json
        original = PushSubscription.find_by!(endpoint: params[:endpoint])
        post push_subscriptions_path, params: params.merge(endpoint: params[:endpoint] + "-rotated", auth_key: "bad"), as: :json
        expect(response).to have_http_status(:unprocessable_content)
        expect(original.reload.endpoint).to eq(params[:endpoint])
        expect(user.push_subscriptions.count).to eq(1)
      end

      it "does not let another browser claim another account's endpoint" do
        other = create(:push_subscription, endpoint: params[:endpoint])
        post push_subscriptions_path, params: params, as: :json
        expect(response).to have_http_status(:conflict)
        expect(other.reload.user_id).not_to eq(user.id)
      end

      it "rejects private network endpoints" do
        post push_subscriptions_path, params: params.merge(endpoint: "https://127.0.0.1/internal"), as: :json
        expect(response).to have_http_status(:unprocessable_content)
        expect(user.push_subscriptions).to be_empty
      end

      it "associates the subscription with the current user" do
        post push_subscriptions_path, params: params, as: :json

        subscription = PushSubscription.last
        expect(subscription.user).to eq(user)
        expect(subscription.endpoint).to eq(params[:endpoint])
      end

      it "updates an existing subscription with the same endpoint" do
        create(:push_subscription, user: user, endpoint: params[:endpoint])
        new_auth = Base64.urlsafe_encode64(SecureRandom.random_bytes(16), padding: false)

        expect {
          post push_subscriptions_path, params: params.merge(auth_key: new_auth), as: :json
        }.not_to change(PushSubscription, :count)

        expect(PushSubscription.find_by(endpoint: params[:endpoint]).auth_key).to eq(new_auth)
      end
    end

    context "when not logged in" do
      it "redirects to login" do
        post push_subscriptions_path, params: params, as: :json
        expect(response).to have_http_status(:redirect)
      end
    end
  end

  describe "DELETE /push_subscriptions" do
    context "when logged in" do
      before { login_via_session(user) }

      it "destroys the subscription matching the endpoint" do
        subscription = create(:push_subscription, user: user)

        expect {
          delete push_subscriptions_path, params: { endpoint: subscription.endpoint }, as: :json
        }.to change(PushSubscription, :count).by(-1)

        expect(response).to have_http_status(:ok)
      end

      it "returns ok even if subscription not found" do
        delete push_subscriptions_path, params: { endpoint: "https://nonexistent.com" }, as: :json
        expect(response).to have_http_status(:ok)
      end

      it "does not destroy another user's subscription" do
        other_user = create(:user)
        subscription = create(:push_subscription, user: other_user)

        expect {
          delete push_subscriptions_path, params: { endpoint: subscription.endpoint }, as: :json
        }.not_to change(PushSubscription, :count)
      end
    end
  end

  describe "POST /push_subscriptions/test" do
    context "when logged in" do
      before { login_via_session(user) }

      it "returns unprocessable entity if user has no subscriptions" do
        post test_push_subscriptions_path, as: :json
        expect(response).to have_http_status(:unprocessable_entity)
        json = JSON.parse(response.body)
        expect(json["success"]).to be false
      end

      it "sends a test webpush payload when subscriptions exist" do
        subscription = build(:push_subscription, user: user)
        post push_subscriptions_path, params: subscription.attributes.slice("endpoint", "p256dh_key", "auth_key"), as: :json
        allow(WebPushService).to receive(:configured?).and_return(true)
        allow(WebPush).to receive(:payload_send).and_return(true)

        post test_push_subscriptions_path, as: :json

        expect(response).to have_http_status(:ok)
        json = JSON.parse(response.body)
        expect(json["success"]).to be true
        expect(json["sent_count"]).to eq(1)
        expect(WebPush).to have_received(:payload_send)
      end
    end

    context "when not logged in" do
      it "redirects to login" do
        post test_push_subscriptions_path, as: :json
        expect(response).to have_http_status(:redirect)
      end
    end
  end
end
