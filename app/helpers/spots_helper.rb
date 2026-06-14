# frozen_string_literal: true

module SpotsHelper
  def capitalize_name(name)
    name.titleize if name.present?
  end
end
