class OnScheduleStatistic
  attr_reader :user, :challenge, :date_range

  def initialize(user, challenge, date_range = nil)
    @user, @challenge, @date_range = user, challenge, date_range
  end

  def self.batch_percentages(user_ids, challenge)
    ReadingCreditStatistics.new(challenge, user_ids).by_user_id.transform_values { |row| row[:on_schedule_percentage] }
  end

  def percentage = credit[:on_schedule_percentage]
  def on_schedule_count = credit[:on_target]
  def scheduled_readings_to_date = credit[:scheduled]
  def total_completed_count
    user.user_readings.joins(:reading).where(readings: { challenge_id: challenge.id }).count
  end

  private

  def credit
    @credit ||= ReadingCreditStatistics.new(challenge, [ user.id ], date_range).by_user_id.fetch(user.id)
  end
end
