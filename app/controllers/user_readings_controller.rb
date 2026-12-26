class UserReadingsController < ApplicationController
  before_action :require_login

  rescue_from ActionController::InvalidAuthenticityToken do
    flash[:notice] = "Your session refreshed — please tap Mark as Read again."
    redirect_to params[:date].present? ? reading_path(date: params[:date]) : reading_path
  end

  def create
    @reading = authorized_readings.find(params[:reading_id])
    challenge = @reading.challenge

    unless challenge&.timezone.present?
      flash[:alert] = "Challenge timezone not set for this reading."
      redirect_to params[:date].present? ? reading_path(date: params[:date]) : reading_path
      return
    end

    # Early and late reading both count as complete, but never as on target.
    completed_on = Time.current.in_time_zone(challenge.timezone).to_date
    other_active_readers = (ReadingPresence.active_user_ids(@reading.id) - [ current_user.id ]).size

    @user_reading = current_user.user_readings.build(
      reading: @reading,
      completed_on: completed_on,
      active_readers_at_completion: other_active_readers
    )

    if @user_reading.save
      streak_result = process_completion(@user_reading)
      if streak_result[:milestone_reached] || streak_result[:freeze_awarded]
        flash[:streak_celebration] = {
          "streak" => streak_result[:current_streak],
          "milestone" => streak_result[:milestone_reached],
          "freeze_awarded" => streak_result[:freeze_awarded],
          "freeze_reason" => streak_result[:freeze_award_reason],
          "freezes_available" => streak_result[:freezes_available],
          "max_freezes" => streak_result[:max_freezes]
        }
      end

      chapter_title = "#{helpers.book_number_to_name(@reading.book_number)} #{@reading.chapter_number}"
      day_readings = challenge.readings.where(scheduled_date: @reading.scheduled_date).order(:book_number, :chapter_number)
      if day_readings.size > 1
        completed_ids = current_user.user_readings.where(reading_id: day_readings.map(&:id)).pluck(:reading_id)
        remaining = day_readings.reject { |r| completed_ids.include?(r.id) }
        if remaining.any?
          next_chapter = "#{helpers.book_number_to_name(remaining.first.book_number)} #{remaining.first.chapter_number}"
          flash[:notice] = "Marked #{chapter_title} as read (#{completed_ids.size}/#{day_readings.size} for this day). Next up: #{next_chapter}."
        else
          flash[:notice] = "Marked #{chapter_title} as read — all #{day_readings.size} chapters for this day completed!"
        end
      else
        flash[:notice] = "Marked #{chapter_title} as read!"
      end
    elsif current_user.user_readings.exists?(reading_id: @reading.id)
      chapter_title = "#{helpers.book_number_to_name(@reading.book_number)} #{@reading.chapter_number}"
      flash[:notice] = "#{chapter_title} is already marked as read."
    else
      # Handle potential errors
      flash[:alert] = @user_reading.errors.full_messages.to_sentence.presence || "Could not mark as read."
    end

    # Preserve the selected date when redirecting
    redirect_to params[:date].present? ? reading_path(date: params[:date]) : reading_path
  rescue ActiveRecord::RecordNotUnique
    redirect_to reading_path(date: params[:date]), notice: "This reading is already marked as read."
  end

  private

  def process_completion(completion)
    ProcessReadingCompletionJob.perform_later(completion.id)
    {}
  rescue StandardError => e
    # The durable unprocessed completion is recovered by DispatchNotificationsJob.
    Rails.logger.error("reading_effects_pending completion_id=#{completion.id} error=#{e.class}")
    {}
  end
end
