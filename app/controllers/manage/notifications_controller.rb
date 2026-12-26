class Manage::NotificationsController < Manage::BaseController
  rate_limit to: 5, within: 1.hour, only: :create,
    by: -> { "#{current_user.id}/#{@challenge.id}" },
    with: -> { redirect_to new_challenge_manage_notification_path(@challenge), alert: "Please wait before sending more announcements." }

  def new
    @notification = ChallengeNotification.new(title: @challenge.title)
    prepare_form
  end

  def create
    @notification = ChallengeNotification.new(params.require(:challenge_notification).permit(:title, :body, :submission_token))
    @notification.title = @notification.title.to_s.strip
    @notification.body = @notification.body.to_s.strip
    valid = @notification.valid?
    submission = verifier.verified(@notification.submission_token, purpose: token_purpose)
    @notification.errors.add(:base, "This form expired. Please review your message and send again.") unless submission.is_a?(String)
    @notification.errors.add(:base, "Push notifications are not configured. Please contact the site administrator.") unless WebPushService.configured?
    if valid && @notification.errors.empty?
      count = @notification.queue!(challenge: @challenge, sender: current_user, submission_id: submission)
      redirect_to challenge_manage_dashboard_path(@challenge), status: :see_other,
        notice: count.positive? ? "Notification queued for #{count} devices. Delivery depends on device permissions and connectivity." : "No eligible devices found. No notifications were queued."
    else
      prepare_form
      render :new, status: :unprocessable_content
    end
  end

  private

  def prepare_form
    subscriptions = ChallengeNotification.subscriptions(@challenge)
    @device_count = subscriptions.count
    @recipient_count = subscriptions.distinct.count(:user_id)
    unless verifier.verified(@notification.submission_token, purpose: token_purpose).is_a?(String)
      @notification.submission_token = verifier.generate(SecureRandom.uuid, purpose: token_purpose, expires_in: 2.hours)
    end
  end

  def verifier
    Rails.application.message_verifier("challenge-announcement")
  end

  def token_purpose
    "challenge/#{@challenge.id}/sender/#{current_user.id}"
  end
end
