# frozen_string_literal: true

class SendReadingNotificationJob < ApplicationJob
  include ApplicationHelper

  queue_as :default

  def perform(user_id, reading_id)
    user = User.find_by(id: user_id)
    reading = Reading.find_by(id: reading_id)
    return unless user && reading

    challenge = reading.challenge
    return unless challenge

    # Only notify for today's readings
    today = Time.current.in_time_zone(challenge.timezone).to_date
    return unless reading.scheduled_date == today

    # Find the user's group for this challenge
    group = user.groups.find_by(challenge_id: challenge.id)
    return unless group

    group_member_ids = group.users.where.not(id: user.id).pluck(:id)
    return if group_member_ids.empty?

    book_name = book_number_to_name(reading.book_number)
    reading_title = "#{book_name} #{reading.chapter_number}"

    group.users.where(id: group_member_ids).find_each do |member|
      NotificationDelivery.push(user: member, challenge: challenge, kind: "activity", key: "#{user.id}/#{reading.id}",
        title: "#{user.username} read #{reading_title}", body: "in #{group.name}",
        path: Rails.application.routes.url_helpers.reading_path(challenge_id: challenge.id, date: today, reading_id: reading.id),
        tag: "activity-#{user.id}-#{reading.id}", expires_at: today.in_time_zone(challenge.timezone).end_of_day)
    end
  end
end
