# frozen_string_literal: true

require 'rails_helper'
require 'erb_lint/all'

Dir[File.expand_path('../../../.erb_linters/*.rb', __dir__)].each { |file| require file }

# The house ERB linters behind docs/engineering_principles.md. They touch no
# database: each example lints a snippet and reads the messages back.
RSpec.describe 'House ERB linters' do
  def messages(linter_class, source)
    linter = linter_class.new(ERBLint::FileLoader.new('.'), linter_class.config_schema.new)
    linter.run(ERBLint::ProcessedSource.new('app/views/example.html.erb', source))
    linter.offenses.map(&:message)
  end

  describe ERBLint::Linters::HouseButtons do
    it 'accepts the Material button classes the stylesheet defines' do
      source = <<~ERB
        <%= link_to 'Go', root_path, class: 'm3-btn m3-btn--filled m3-btn--large' %>
        <button type="submit" class="m3-btn m3-btn--text">Go</button>
        <%= button_to 'Delete', post_path(post), method: :delete,
                      class: 'm3-btn m3-btn--error' %>
        <button type="button" class="m3-chip">Chip</button>
      ERB
      expect(messages(described_class, source)).to be_empty
    end

    it 'fails a Bootstrap button class' do
      expect(messages(described_class, '<a class="btn btn-primary" href="/">Go</a>'))
        .to contain_exactly(/`btn` is a Bootstrap button class/, /`btn-primary` is a Bootstrap button class/)
    end

    it 'fails an m3-btn modifier the stylesheet does not define' do
      expect(messages(described_class, %(<%= link_to 'Go', root_path, class: "m3-btn m3-btn--fillled" %>)))
        .to contain_exactly(/`m3-btn--fillled` is not defined in the stylesheets/)
    end

    it 'fails a button tag with no class' do
      expect(messages(described_class, '<button type="submit">Go</button>'))
        .to contain_exactly(/This button has no class/)
    end

    it 'fails a button helper with no class' do
      expect(messages(described_class, "<%= submit_tag 'Go' %>\n<%= f.submit %>"))
        .to contain_exactly(/passes no `class:`/, /passes no `class:`/)
    end
  end

  describe ERBLint::Linters::MaterialActionEvent do
    it 'accepts an explicit event on a Material web component' do
      source = '<md-icon-button data-action="click->menu#open keydown.enter->menu#open"></md-icon-button>'
      expect(messages(described_class, source)).to be_empty
    end

    it 'accepts the shorthand on a native element' do
      expect(messages(described_class, '<button class="x" data-action="menu#open">Go</button>')).to be_empty
    end

    it 'fails the shorthand on a Material web component' do
      expect(messages(described_class, '<md-icon-button data-action="menu#open"></md-icon-button>'))
        .to contain_exactly(/`menu#open` on <md-icon-button> names no event/)
    end
  end

  describe ERBLint::Linters::BlockTagCode do
    it 'accepts the rounded coordinates and unrelated names' do
      source = <<~ERB
        <% if spot.display_lat(current_user) && spot.lat_long_present? %>x<% end %>
        <% if Rails.env.production? %>x<% end %>
      ERB
      expect(messages(described_class, source)).to be_empty
    end

    it 'fails a raw coordinate read in a tag that opens a block' do
      source = "<% if spot.lat %>x<% end %>\n<% [spot&.long].each do |value| %>x<% end %>"
      expect(messages(described_class, source))
        .to contain_exactly(/reads the exact location/, /reads the exact location/)
    end

    it 'fails a test-only branch' do
      expect(messages(described_class, '<% unless Rails.env.test? %>x<% end %>'))
        .to contain_exactly(/No test-only branches in templates/)
    end

    it 'leaves whole statements to the Rubocop linter' do
      expect(messages(described_class, '<%= spot.lat %>')).to be_empty
    end
  end
end
