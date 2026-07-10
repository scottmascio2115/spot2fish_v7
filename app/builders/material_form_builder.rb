# frozen_string_literal: true

# Renders @material/web form components. They are form-associated custom
# elements (ElementInternals), so giving them standard Rails field names
# makes params arrive exactly as they would from native inputs.
class MaterialFormBuilder < ActionView::Helpers::FormBuilder
  include ComboboxFields

  def md_text_field(attribute, label: nil, type: nil, supporting_text: nil, **options)
    attrs = base_field_attrs(attribute, label, options)
    attrs[:type] = type if type
    attrs['supporting-text'] = supporting_text if supporting_text
    @template.content_tag('md-outlined-text-field', '', attrs)
  end

  def md_textarea(attribute, label: nil, rows: 3, **)
    md_text_field(attribute, label: label, type: 'textarea', rows: rows, **)
  end

  def md_select(attribute, collection, label: nil, prompt: nil, **options)
    current = (options.delete(:selected) || object_value(attribute)).to_s
    option_tags = []
    option_tags << md_option('', prompt, current.blank?) if prompt
    option_tags += collection.map do |item|
      value, text = option_value_and_text(item)
      md_option(value, text, value.to_s == current)
    end

    attrs = base_field_attrs(attribute, label, options)
    @template.content_tag('md-outlined-select', @template.safe_join(option_tags), attrs)
  end

  def md_checkbox(attribute, label_text = nil, multiple: false, **options, &block)
    box = @template.content_tag('md-checkbox', '', checkbox_attrs(attribute, multiple, options))
    text = block ? @template.capture(&block) : (label_text || attribute.to_s.humanize)
    @template.content_tag(:label, @template.safe_join([box, text], ' '), class: 'm3-checkbox-row')
  end

  def md_submit(text, icon: nil, **options)
    content = icon ? @template.safe_join([@template.content_tag('md-icon', icon, slot: 'icon'), text], ' ') : text
    @template.content_tag('md-filled-button', content, { type: 'submit' }.merge(options))
  end

  private

  def base_field_attrs(attribute, label, options)
    attrs = {
      label: label || attribute.to_s.humanize,
      name: field_name(attribute),
      id: field_id(attribute)
    }
    value = options.key?(:value) ? options.delete(:value) : object_value(attribute)
    attrs[:value] = value if value.present?
    attrs.merge!(error_attrs(attribute))
    attrs.merge(options)
  end

  def checkbox_attrs(attribute, multiple, options)
    value = options.delete(:value) || '1'
    checked = options.delete(:checked)
    checked = checkbox_checked?(attribute) if checked.nil?

    attrs = {
      name: field_name(attribute, multiple: multiple),
      value: value,
      'touch-target' => 'wrapper'
    }.merge(options)
    attrs[:checked] = true if checked
    attrs
  end

  def error_attrs(attribute)
    errors = object&.errors&.full_messages_for(attribute)
    return {} if errors.blank?

    { error: true, 'error-text' => errors.to_sentence, 'aria-invalid' => 'true' }
  end

  def md_option(value, text, selected)
    attrs = { value: value }
    attrs[:selected] = true if selected
    headline = @template.content_tag(:div, text, slot: 'headline')
    @template.content_tag('md-select-option', headline, attrs)
  end

  def option_value_and_text(item)
    case item
    when Array then [item.last, item.first]
    else
      item.respond_to?(:id) && !item.is_a?(String) && !item.is_a?(Symbol) ? [item.id, item.name] : [item, item]
    end
  end

  def object_value(attribute)
    object.public_send(attribute) if object.respond_to?(attribute)
  end

  def checkbox_checked?(attribute)
    value = object_value(attribute)
    ActiveModel::Type::Boolean.new.cast(value) || false
  end
end
