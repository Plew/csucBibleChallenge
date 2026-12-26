class ProcessReadingCompletionJob < ApplicationJob
  queue_as :default

  def perform(id)
    completion = UserReading.find_by(id: id)
    return {} unless completion
    completion.with_lock do
      return {} if completion.effects_processed_at
      user = completion.user
      challenge = completion.reading.challenge
      unless user.user_challenge_enrollments.exists?(challenge_id: challenge.id)
        completion.update!(effects_processed_at: Time.current)
        return {}
      end
      result = StreakService.new(user, challenge).process_reading_completion!(completion.reading, completion.completed_on)
      CheckBadgesJob.perform_later(user.id, challenge.id)
      SendReadingNotificationJob.perform_later(user.id, completion.reading_id)
      completion.update!(effects_processed_at: Time.current)
      result
    end
  end
end
