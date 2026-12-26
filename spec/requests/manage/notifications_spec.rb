require "rails_helper"

RSpec.describe "Challenge admin push announcements", type: :request do
  include ActiveSupport::Testing::TimeHelpers

  let(:owner) { create(:user) }
  let(:challenge) { create(:challenge, creator: owner) }
  let(:member) { create(:user, group_reminder_push: true) }
  let!(:enrollment) { create(:user_challenge_enrollment, user: member, challenge: challenge) }
  let!(:subscription) { create(:push_subscription, user: member) }

  before do
    login_via_session(owner)
    allow(WebPushService).to receive(:configured?).and_return(true)
  end

  def form_token
    get new_challenge_manage_notification_path(challenge)
    Nokogiri::HTML(response.body).at_css('input[name="challenge_notification[submission_token]"]')["value"]
  end

  def send_message(token, **attributes)
    post challenge_manage_notifications_path(challenge), params: {
      challenge_notification: { title: "Reading together", body: "Join us tonight!", submission_token: token }.merge(attributes)
    }
  end

  it "links the form from the challenge dashboard and shows the eligible audience" do
    get challenge_manage_dashboard_path(challenge)
    expect(response.body).to include(new_challenge_manage_notification_path(challenge))
    form_token
    expect(response.body).to include("1 participant · 1 device")
  end

  it "queues only opted-in enrolled devices and does not send synchronously" do
    outsider = create(:push_subscription)
    opted_out = create(:user, group_reminder_push: false)
    create(:user_challenge_enrollment, user: opted_out, challenge: challenge)
    create(:push_subscription, user: opted_out)
    token = form_token
    expect(WebPush).not_to receive(:payload_send)
    expect { send_message(token) }.to change(NotificationDelivery, :count).by(1)
    delivery = NotificationDelivery.last
    expect(delivery.push_subscription).to eq(subscription)
    expect(delivery.push_subscription).not_to eq(outsider)
    expect(delivery.kind).to eq("announcement")
    expect(delivery.payload).to include("title" => "Reading together", "body" => "Join us tonight!",
      "path" => reading_path(challenge_id: challenge.id))
    expect(delivery.expires_at).to be_within(5.seconds).of(24.hours.from_now)
    expect(response).to redirect_to(challenge_manage_dashboard_path(challenge))
  end

  it "deduplicates a repeated form submission" do
    token = form_token
    expect { 2.times { send_message(token) } }.to change(NotificationDelivery, :count).by(1)
  end

  it "rejects an empty or oversized message without queuing" do
    token = form_token
    expect { send_message(token, title: " ", body: "a" * 501) }.not_to change(NotificationDelivery, :count)
    expect(response).to have_http_status(:unprocessable_content)
    expect(response.body).to include("Title can&#39;t be blank", "Body is too long")
  end

  it "rejects forged submission tokens" do
    expect { send_message("forged") }.not_to change(NotificationDelivery, :count)
    expect(response).to have_http_status(:unprocessable_content)
  end

  it "rejects tokens issued for another challenge" do
    token = form_token
    other = create(:challenge, creator: owner)
    post challenge_manage_notifications_path(other), params: { challenge_notification: { title: "Hi", body: "Hello", submission_token: token } }
    expect(response).to have_http_status(:unprocessable_content)
    expect(NotificationDelivery.count).to eq(0)
  end

  it "rejects expired forms and supplies a fresh token for retry" do
    token = form_token
    travel 3.hours do
      expect { send_message(token) }.not_to change(NotificationDelivery, :count)
      expect(response).to have_http_status(:unprocessable_content)
      expect(response.body).to include("This form expired")
      replacement = Nokogiri::HTML(response.body).at_css('input[name="challenge_notification[submission_token]"]')["value"]
      expect(replacement).not_to eq(token)
    end
  end

  it "does not authorize an owner of a different challenge" do
    token = form_token
    other_owner = create(:user)
    create(:challenge, creator: other_owner)
    login_via_session(other_owner)
    expect { send_message(token) }.not_to change(NotificationDelivery, :count)
    expect(response).to redirect_to(root_path)
  end

  it "reports an empty audience without queuing" do
    subscription.destroy!
    send_message(form_token)
    expect(NotificationDelivery.count).to eq(0)
    expect(flash[:notice]).to include("No eligible devices")
  end

  it "rejects a non-admin member" do
    token = form_token
    login_via_session(member)
    expect { send_message(token) }.not_to change(NotificationDelivery, :count)
    expect(response).to redirect_to(root_path)
    get new_challenge_manage_notification_path(challenge)
    expect(response).to redirect_to(root_path)
  end

  it "requires login" do
    login_via_session(nil)
    expect { send_message("anything") }.not_to change(NotificationDelivery, :count)
    expect(response).to redirect_to(new_user_session_path)
  end

  it "allows a challenge organizer" do
    enrollment.update!(role: "organizer")
    login_via_session(member)
    send_message(form_token)
    expect(response).to have_http_status(:see_other)
  end

  it "allows site administrators" do
    login_via_session(create(:user, admin: true))
    send_message(form_token)
    expect(response).to have_http_status(:see_other)
  end

  it "honors opt-outs and unenrollment made after queuing" do
    send_message(form_token)
    delivery = NotificationDelivery.last
    expect(delivery).to be_permitted
    User.find(member.id).update!(group_reminder_push: false)
    expect(delivery.reload).not_to be_permitted
    User.find(member.id).update!(group_reminder_push: true)
    enrollment.destroy!
    expect(delivery.reload).not_to be_permitted
  end

  it "reports missing provider configuration without queuing" do
    token = form_token
    allow(WebPushService).to receive(:configured?).and_return(false)
    expect { send_message(token) }.not_to change(NotificationDelivery, :count)
    expect(response).to have_http_status(:unprocessable_content)
    expect(response.body).to include("Push notifications are not configured")
  end
end
