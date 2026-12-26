class Manage::SettingsController < Manage::BaseController
  def edit
  end

  def update
    if @challenge.update(settings_params)
      redirect_to challenge_manage_dashboard_path(@challenge), notice: t("manage.settings.updated")
    else
      render :edit, status: :unprocessable_entity
    end
  end

  private

  def settings_params
    permitted = params.require(:challenge).permit(
      :title, :name, :description, :start_date, :timezone, :hidden, :locked,
      :verse_comments_enabled, :message_of_the_day, :auto_remove_inactive_from_groups,
      :stats_start_date, :stats_end_date,
      :streak_freezes_enabled, :max_streak_freezes, :initial_streak_freezes,
      :freeze_milestone_interval, :freeze_comeback_grace,
      freeze_reward_weeks: []
    )
    if permitted.key?(:freeze_reward_weeks)
      permitted[:freeze_reward_weeks] = Array(permitted[:freeze_reward_weeks]).map(&:to_i).select(&:positive?).uniq.sort
    end
    permitted
  end
end
