# frozen_string_literal: true

module SpotsHelper
  def capitalize_name(name)
    name.titleize if name.present?
  end

  def find_color(color)
    return nil unless color

    Spot::HEX_VALUES[color.to_sym]
  end
end
