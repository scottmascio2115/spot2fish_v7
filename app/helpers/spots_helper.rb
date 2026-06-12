# frozen_string_literal: true

module SpotsHelper
  def capitalize_name(name)
    name.titleize if name.present?
  end

  def find_color(color)
    return nil unless color

    Spot::HEX_VALUES[color.to_sym]
  end

  # Readable text color for content rendered on top of a spot color band
  def find_on_color(color)
    return '#FFFFFF' unless color

    Spot::LIGHT_COLORS.include?(color.to_sym) ? '#212121' : '#FFFFFF'
  end
end
