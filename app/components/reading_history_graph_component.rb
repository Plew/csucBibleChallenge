# frozen_string_literal: true

class ReadingHistoryGraphComponent < ViewComponent::Base
  include ApplicationHelper

  def initialize(total_days:, completed_days: [], start_date: nil, current_day: nil)
    @total_days = total_days
    # completed_days is an array of hashes: [{day: 0, on_time: true, frozen: false}, ...]
    @completed_days_map = completed_days.each_with_object({}) do |day_info, hash|
      hash[day_info[:day]] = {
        on_time: day_info[:on_time],
        frozen: day_info[:frozen] == true
      }
    end
    @start_date = start_date || Date.current
    @current_day = current_day
  end

  def days
    (0...@total_days).map do |day_number|
      info = @completed_days_map[day_number]
      {
        number: day_number,
        date: @start_date + day_number.days,
        completed: !info.nil?,
        on_time: info ? info[:on_time] : false,
        frozen: info ? info[:frozen] : false,
        is_current: @current_day == day_number
      }
    end
  end

  def day_class(day)
    base_classes = "w-3 h-3 rounded-sm transition-colors duration-200 relative cursor-pointer"

    if day[:frozen]
      "#{base_classes} bg-info"
    elsif day[:completed]
      if day[:on_time]
        # Completed on time: solid green
        "#{base_classes} bg-success"
      else
        # Completed late: outlined - class without color
        "#{base_classes} border-2 bg-transparent"
      end
    else
      # Not completed: gray
      "#{base_classes} bg-base-300"
    end
  end

  def day_style(day)
    # For late readings, set border color to match the success color exactly
    if day[:completed] && !day[:on_time] && !day[:frozen]
      # Get the CSS variable for success color from DaisyUI
      "border-color: oklch(var(--su));"
    end
  end

  def tooltip_text(day)
    if day[:frozen]
      status = t("common.protected_by_freeze", default: "❄️ Protected by Streak Freeze")
    elsif day[:completed]
      status = day[:on_time] ? t("common.completed_on_time") : t("common.completed_late")
    else
      status = t("common.not_completed")
    end
    "#{t('common.day')} #{day[:number] + 1}: #{day[:date].strftime('%b %d, %Y')} - #{status}"
  end
end
