class PokesController < ApplicationController
  before_action :require_login

  def create
    @group = current_user.groups.find(params[:group_id])
    challenge = @group.challenge
    pokee = @group.users.find(params[:pokee_id])

    today = Time.current.in_time_zone(challenge.timezone)
    today_date = today.to_date

    is_after_9pm = today.hour >= 21

    unless is_after_9pm
      redirect_to group_path(@group), alert: t("pokes.too_early")
      return
    end

    unless pokee.push_subscriptions.exists?
      redirect_to group_path(@group), alert: t("pokes.no_push")
      return
    end

    reading_ids = challenge.readings.where(scheduled_date: today_date).pluck(:id)
    if reading_ids.empty? || pokee.user_readings.where(reading_id: reading_ids).count == reading_ids.size
      redirect_to group_path(@group), alert: t("pokes.already_read")
      return
    end

    poke = Poke.new(
      poker: current_user,
      pokee: pokee,
      challenge: challenge,
      poked_on: today_date
    )

    if poke.save
      SendPokeNotificationJob.perform_later(poke.id)
      respond_to do |format|
        format.turbo_stream do
          render turbo_stream: turbo_stream.replace(
            "poke_button_#{pokee.id}",
            partial: "pokes/poked_indicator",
            locals: { user: pokee }
          )
        end
        format.html { redirect_to group_path(@group), notice: t("pokes.success") }
      end
    else
      redirect_to group_path(@group), alert: poke.errors.full_messages.first
    end
  end
end
