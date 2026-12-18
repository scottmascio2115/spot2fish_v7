# frozen_string_literal: true

require 'rails_helper'

# md_combobox (MaterialFormBuilder): the S2F-100 "Your usual" group.
RSpec.describe ComboboxFields, type: :helper do
  let(:walleye) { build_stubbed(:fish, id: 3, name: 'Walleye') }
  let(:bass) { build_stubbed(:fish, id: 1, name: 'Bass') }
  let(:pike) { build_stubbed(:fish, id: 2, name: 'Pike') }
  let(:fishes) { [bass, pike, walleye] }

  def combobox(usual: nil, catch_record: Catch.new)
    builder = MaterialFormBuilder.new(:catch, catch_record, helper, {})
    options = { label: 'What did you catch?', prompt: 'Search species…' }
    options[:usual] = usual unless usual.nil?
    Nokogiri::HTML5.fragment(builder.md_combobox(:fish_id, fishes, **options))
  end

  def rows(html)
    html.css('ul[role="listbox"] > li').map { |li| [li['role'], li.text, li['data-value']] }
  end

  it 'renders Your usual and All species groups without duplicates' do
    html = combobox(usual: [walleye.id, bass.id])

    expect(rows(html)).to eq([
                               ['presentation', 'Your usual', nil],
                               ['option', 'Walleye', '3'],
                               ['option', 'Bass', '1'],
                               ['presentation', 'All species', nil],
                               ['option', 'Pike', '2']
                             ])
    expect(html.css('li.m3-combobox__group').size).to eq(2)
  end

  it 'marks the chosen species selected inside the usual group' do
    html = combobox(usual: [walleye.id], catch_record: Catch.new(fish_id: walleye.id))

    expect(html.css('li[aria-selected="true"]').map(&:text)).to eq(['Walleye'])
  end

  it 'ignores a usual id that is not in the collection' do
    html = combobox(usual: [99, pike.id])

    expect(rows(html).map(&:second)).to eq(['Your usual', 'Pike', 'All species', 'Bass', 'Walleye'])
  end

  it 'leaves out the All species heading when every species is usual' do
    html = combobox(usual: [pike.id, walleye.id, bass.id])

    expect(rows(html).map(&:second)).to eq(['Your usual', 'Pike', 'Walleye', 'Bass'])
  end

  it 'renders the plain list when usual is empty' do
    expect(combobox(usual: []).to_html).to eq(combobox.to_html)
    expect(rows(combobox(usual: []))).to eq([%w[option Bass 1], %w[option Pike 2], %w[option Walleye 3]])
  end
end
