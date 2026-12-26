# frozen_string_literal: true

class SendPokeNotificationJob < ApplicationJob
  queue_as :default

  def perform(poke_id)
    poke = Poke.find_by(id: poke_id)
    return unless poke

    poker = poke.poker
    pokee = poke.pokee
    return unless poker && pokee

    NotificationDelivery.push(
      user: pokee, challenge: poke.challenge, kind: "poke", key: poke.id,
      expires_at: poke.poked_on.in_time_zone(poke.challenge.timezone).end_of_day,
      title: I18n.t("pokes.notification", username: poker.username),
      body: poke.challenge.title,
      path: Rails.application.routes.url_helpers.reading_path(challenge_id: poke.challenge_id, date: poke.poked_on),
      tag: "poke-#{poke.challenge_id}-#{poke.poked_on}"
    )
  end
end
