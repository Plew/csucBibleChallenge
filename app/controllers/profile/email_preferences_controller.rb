class Profile::EmailPreferencesController < Profile::BaseController
  # GET /profile/email_preferences/edit
  def edit
    @user = current_user
  end

  # PATCH /profile/email_preferences
  def update
    @user = current_user

    if @user.update(email_preferences_params)
      redirect_to edit_profile_email_preferences_path, notice: "Notification preferences updated successfully."
    else
      render :edit, status: :unprocessable_content
    end
  end

  private

  def email_preferences_params
    if params[:user].present?
      params.require(:user).permit(
        :daily_email,
        :daily_email_hour,
        :timezone,
        :streak_reminder_email,
        :streak_reminder_push,
        :group_reminder_email,
        :group_reminder_push,
        :smart_reminder_enabled,
        :evening_reminder_hour
      )
    else
      ActionController::Parameters.new({ daily_email: false }).permit(:daily_email, :daily_email_hour)
    end
  end
end
