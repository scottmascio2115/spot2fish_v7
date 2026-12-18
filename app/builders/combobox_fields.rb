# frozen_string_literal: true

# Mixed into MaterialFormBuilder: the searchable `md_combobox` field and its
# private rendering helpers. Kept in its own module so the builder stays lean.
# Relies on the host builder's `@template`, `field_id`, `field_name`,
# `object_value`, and `option_value_and_text`.
module ComboboxFields
  COMBOBOX_INPUT_ACTION = 'input->combobox#filter focus->combobox#open keydown->combobox#navigate'

  # A type-to-filter picker for long collections (e.g. the fish species list).
  # Renders a hidden field that carries the real value, a visible (name-less, so
  # it never submits) md-outlined-text-field as the search box, and a listbox of
  # options. All interaction is driven by the `combobox` Stimulus controller.
  #
  # `usual:` (ids, in order) puts those options under a "Your usual" heading on
  # top and the rest under "All species" (S2F-100); empty gives the plain list.
  def md_combobox(attribute, collection, label: nil, prompt: nil, **options)
    usual = options.delete(:usual) || []
    current = (options.delete(:selected) || object_value(attribute)).to_s
    options_data = collection.map { |item| option_value_and_text(item) }
    # Surface inline validation on the search box (error/error-text/aria-invalid),
    # the same as md_text_field/md_select, so a missing required pick is obvious.
    field_options = options.merge(label: label, prompt: prompt, **error_attrs(attribute))
    parts = combobox_parts(attribute, combobox_groups(options_data, usual), current, field_options)
    @template.content_tag(:div, @template.safe_join(parts),
                          class: 'm3-combobox', data: { controller: 'combobox' })
  end

  private

  # [[heading or nil, [[value, text], ...]], ...]: one unnamed group (the
  # plain list) unless some usual id is in the collection.
  def combobox_groups(options_data, usual)
    keys = usual.map(&:to_s)
    top = options_data.select { |value, _| keys.include?(value.to_s) }.sort_by { |value, _| keys.index(value.to_s) }
    return [[nil, options_data]] if top.empty?

    rest = options_data - top
    [['Your usual', top], (['All species', rest] if rest.any?)].compact
  end

  # The three children of a combobox: hidden value, search box, option list.
  # `field_options` carries :label/:prompt plus any passthrough html options.
  def combobox_parts(attribute, groups, current, field_options)
    list_id = "#{field_id(attribute)}_list"
    current_label = groups.flat_map(&:last).find { |value, _| value.to_s == current }&.last
    [
      @template.hidden_field_tag(field_name(attribute), current.presence,
                                 id: field_id(attribute), data: { combobox_target: 'value' }),
      combobox_search_field(list_id, current_label, field_options),
      combobox_list(groups, current, list_id)
    ]
  end

  # The visible search box. Deliberately carries no `name` so it is never
  # submitted — only the sibling hidden field is. role/aria wire it to the
  # listbox for assistive tech.
  def combobox_search_field(list_id, current_label, field_options)
    options = field_options.dup
    label = options.delete(:label)
    prompt = options.delete(:prompt)
    attrs = { label: label, value: current_label, placeholder: prompt, role: 'combobox',
              autocomplete: 'off', 'aria-autocomplete': 'list', 'aria-expanded': 'false',
              'aria-controls': list_id, data: { combobox_target: 'input', action: COMBOBOX_INPUT_ACTION } }
    @template.content_tag('md-outlined-text-field', '', attrs.merge(options))
  end

  def combobox_list(groups, current, list_id)
    items = groups.flat_map do |heading, options_data|
      options = options_data.map { |value, text| combobox_option(value, text, value.to_s == current) }
      heading ? [combobox_group_heading(heading), *options] : options
    end
    @template.content_tag(:ul, @template.safe_join(items),
                          id: list_id, class: 'm3-combobox__list', role: 'listbox',
                          hidden: true, data: { combobox_target: 'list' })
  end

  # Not an option: the controller reads only [role='option'], so arrow keys
  # and clicks skip it, and filtering hides it once its options are all hidden.
  def combobox_group_heading(text)
    @template.content_tag(:li, text, class: 'm3-combobox__group', role: 'presentation')
  end

  def combobox_option(value, text, selected)
    @template.content_tag(:li, text,
                          class: "m3-combobox__option#{' is-selected' if selected}",
                          role: 'option', 'aria-selected': selected.to_s,
                          data: { value: value, label: text, action: 'click->combobox#select' })
  end
end
