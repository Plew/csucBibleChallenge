class VerseMessagesController < ApplicationController
  before_action :require_login
  before_action :set_reading_and_verse

  def index
    @messages = VerseMessage.for_verse(@reading.id, @verse_number)
                            .includes(user: [ :avatar_attachment, :avatar_blob ])
                            .order(created_at: :desc, id: :desc)
                            .limit(50).to_a.reverse

    render turbo_stream: turbo_stream.replace("verse-chat-messages-#{@reading.id}-#{@verse_number}", partial: "verse_messages/messages", locals: { messages: @messages, current_user: current_user })
  end

  def create
    unless @reading.challenge.verse_comments_enabled?
      head :forbidden
      return
    end

    @message = @reading.verse_messages.build(
      message_params.merge(
        user: current_user,
        verse_number: @verse_number
      )
    )

    if @message.save
      @messages = VerseMessage.for_verse(@reading.id, @verse_number)
                              .includes(user: [ :avatar_attachment, :avatar_blob ])
                              .order(created_at: :desc, id: :desc)
                              .limit(50).to_a.reverse

      render turbo_stream: [
        turbo_stream.replace("verse-chat-messages-#{@reading.id}-#{@verse_number}", partial: "verse_messages/messages", locals: { messages: @messages, current_user: current_user, reading: @reading, verse_number: @verse_number }),
        turbo_stream.replace("verse-new-message-form-#{@reading.id}-#{@verse_number}", partial: "verse_messages/form", locals: { reading: @reading, verse_number: @verse_number, message: VerseMessage.new })
      ]
    else
      render turbo_stream: turbo_stream.replace("verse-new-message-form-#{@reading.id}-#{@verse_number}", partial: "verse_messages/form", locals: { reading: @reading, verse_number: @verse_number, message: @message })
    end
  end

  def destroy
    @message = @reading.verse_messages.where(verse_number: @verse_number).find(params[:id])

    # Only allow users to delete their own messages
    unless @message.user_id == current_user.id
      head :forbidden
      return
    end

    @message.destroy

    @messages = VerseMessage.for_verse(@reading.id, @verse_number)
                            .includes(user: [ :avatar_attachment, :avatar_blob ])
                            .order(created_at: :desc, id: :desc)
                            .limit(50).to_a.reverse

    render turbo_stream: turbo_stream.replace(
      "verse-chat-messages-#{@reading.id}-#{@verse_number}",
      partial: "verse_messages/messages",
      locals: { messages: @messages, current_user: current_user, reading: @reading, verse_number: @verse_number }
    )
  end

  private

  def set_reading_and_verse
    @reading = authorized_readings.find(params[:reading_id])
    @verse_number = params[:verse_number].to_i
  end

  def message_params
    params.require(:verse_message).permit(:content)
  end
end
