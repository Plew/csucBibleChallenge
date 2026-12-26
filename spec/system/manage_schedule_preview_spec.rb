require "rails_helper"

RSpec.describe "Challenge schedule live preview", type: :system do
  it "previews weekday, pace, skipped-date and start-date changes before saving" do
    owner = create(:user)
    challenge = create(:challenge, creator: owner, start_date: Date.new(2026, 9, 4), end_date: Date.new(2026, 9, 7))
    create(:user_challenge_enrollment, user: owner, challenge: challenge)
    # Use a partial book: the preview must not invent chapters 1 through 4 or 9 onward.
    readings = (5..8).map do |chapter|
      create(:reading, challenge: challenge, book_number: 40, chapter_number: chapter,
        scheduled_date: challenge.start_date + chapter - 5)
    end
    original = readings.map(&:scheduled_date)
    system_login_as(owner)
    visit edit_challenge_manage_schedule_path(challenge)
    preview = '[data-challenge-creator-target="scheduleContent"]'
    expect(page).to have_css(preview, text: "Sat, Sep 5, 2026")
    click_button "Mon - Fri Only"
    expect(page).to have_css(preview, text: "Wed, Sep 9, 2026")
    expect(page).not_to have_css(preview, text: "Sat, Sep 5, 2026")
    fill_in "Chapters Per Day", with: "2"
    expect(page).to have_css(preview, text: "Matthew 5, Matthew 6")
    expect(page).to have_css(preview, text: "Mon, Sep 7, 2026")
    find('textarea[name="challenge[skip_dates_text]"]').set("2026-09-07")
    expect(page).to have_css(preview, text: "Tue, Sep 8, 2026")
    find('input[name="challenge[start_date]"]').set("2026-09-07")
    expect(page).to have_css(preview, text: "Starts Tue, Sep 8, 2026")
    expect(readings.map { |reading| reading.reload.scheduled_date }).to eq(original)
    click_button "Save & Update Schedule"
    expect(page).to have_content("Schedule updated")
    expect(readings.map { |reading| reading.reload.scheduled_date }).to eq([
      Date.new(2026, 9, 8), Date.new(2026, 9, 8), Date.new(2026, 9, 9), Date.new(2026, 9, 9)
    ])
    all('[data-challenge-creator-target="readingDayCheckbox"]').each { |checkbox| checkbox.uncheck }
    expect(page).to have_css(preview, text: "Choose at least one reading day")
    click_button "Save & Update Schedule"
    expect(page).to have_content("must leave at least one reading day")
    expect(challenge.reload.skip_days_of_week_list).to eq([ 0, 6 ])
  end
end
