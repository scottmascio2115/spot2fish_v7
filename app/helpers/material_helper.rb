# frozen_string_literal: true

module MaterialHelper
  def m3_icon(name, css: nil)
    content_tag(:span, name, class: ['material-symbols-outlined', css].compact.join(' '), 'aria-hidden': true)
  end

  def m3_link(text, path, variant: :outlined, icon: nil, **options)
    classes = ['m3-btn', "m3-btn--#{variant}", options.delete(:class)].compact.join(' ')
    link_to path, class: classes, **options do
      icon ? safe_join([m3_icon(icon), text], ' ') : text
    end
  end
end
