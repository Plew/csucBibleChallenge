class SessionsController < ApplicationController
  # GET /users/sign_in
  def new
    # If already logged in, redirect to reading page
    redirect_to reading_path, notice: "You are already logged in." if logged_in?
  end

  # POST /users/sign_in
  def create
    @email = params[:session][:email].try(:downcase)
    user = User.find_by(email: @email)

    if user && user.authenticate(params[:session][:password])
      log_in user
      session.delete(:embedded) unless session[:sso_return_to].present? || params[:embed].present?

      # Check for pending reading check-in that was interrupted by an expired session
      if session[:pending_reading_id].present?
        pending_reading_id = session.delete(:pending_reading_id)
        pending_date = session.delete(:pending_reading_date)
        reading = Reading.find_by(id: pending_reading_id)
        if reading && reading.challenge&.timezone.present? && user.challenges.include?(reading.challenge)
          completed_on = Time.current.in_time_zone(reading.challenge.timezone).to_date
          unless user.user_readings.exists?(reading_id: reading.id)
            ur = user.user_readings.build(reading: reading, completed_on: completed_on)
            if ur.save
              begin
                ProcessReadingCompletionJob.perform_later(ur.id)
              rescue StandardError => e
                Rails.logger.error("reading_effects_pending completion_id=#{ur.id} error=#{e.class}")
              end
              chapter_title = "#{helpers.book_number_to_name(reading.book_number)} #{reading.chapter_number}"
              flash[:notice] = "Signed in and marked #{chapter_title} as read!"
            end
          end
          set_active_challenge(reading.challenge)
          redirect_to pending_date.present? ? reading_path(date: pending_date) : reading_path
          return
        end
      end

      # Check for pending SSO return
      if session[:sso_return_to].present?
        return_to = session.delete(:sso_return_to)
        redirect_to auth_sso_path(return_to: return_to)
        return
      end

      # Check for saved return_to path (e.g. campus pairing)
      if session[:user_return_to].present?
        return_to = session.delete(:user_return_to)
        redirect_to return_to
        return
      end

      # Check for group invitation token and auto-enroll
      if session[:group_invitation_token].present?
        group = Group.find_by(token: session[:group_invitation_token])
        if group
          unless current_user.challenges.include?(group.challenge)
            challenge_enrollment = group.challenge.user_challenge_enrollments.new(user: current_user)
            challenge_enrollment.save
          end
          set_active_challenge(group.challenge)

          if current_user.challenges.include?(group.challenge) && !current_user.groups.include?(group)
            group_enrollment = group.user_group_enrollments.new(user: current_user)
            if group_enrollment.save
              session.delete(:group_invitation_token)
              redirect_to group_path(group), notice: "Joined #{group.name}!"
              return
            end
          end
        end
        session.delete(:group_invitation_token)
      end

      # Check for challenge invitation token and auto-enroll
      if session[:challenge_invitation_token].present?
        challenge = Challenge.find_by(invitation_token: session[:challenge_invitation_token])
        if challenge
          unless current_user.challenges.include?(challenge)
            enrollment = challenge.user_challenge_enrollments.new(user: current_user)
            enrollment.save
          end
          set_active_challenge(challenge)
          session.delete(:challenge_invitation_token)
          if challenge.start_date <= Date.current && challenge.end_date >= Date.current
            redirect_to reading_path, notice: "Joined #{challenge.name}!"
          else
            redirect_to challenge_path(challenge), notice: "Joined #{challenge.name}!"
          end
          return
        end
        session.delete(:challenge_invitation_token)
      end

      # Redirect to reading page if user has an active challenge, otherwise to challenge show page
      if user.challenges.any?
        first_challenge = current_active_challenge
        if first_challenge.start_date <= Date.current && first_challenge.end_date >= Date.current
          redirect_to reading_path
        else
          redirect_to challenge_path(first_challenge)
        end
      else
        redirect_to challenges_path
      end
    else
      flash.now[:alert] = "Invalid email/username or password combination"
      render :new, status: :unprocessable_content
    end
  end

  # DELETE /users/sign_out
  def destroy
    log_out # Always clear session, even if invalid
    redirect_to root_url, notice: "Logged out!"
  end
end
