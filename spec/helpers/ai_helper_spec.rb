# frozen_string_literal: true

require 'rails_helper'

RSpec.describe AiHelper, type: :helper do
  describe '#skipper_markdown' do
    it 'renders bold text and bullet lists as HTML' do
      md = "Top picks:\n\n- **Spinnerbaits:** flash and vibrate\n- **Jigs with rattles:** sound near cover"
      html = helper.skipper_markdown(md)

      expect(html).to include('<ul>')
      expect(html).to include('<li>')
      expect(html).to include('<strong>Spinnerbaits:</strong>')
    end

    it 'renders paragraphs' do
      html = helper.skipper_markdown("First tip.\n\nSecond tip.")
      expect(html.scan('<p>').size).to eq(2)
    end

    it 'is html_safe' do
      expect(helper.skipper_markdown('hello')).to be_html_safe
    end

    it 'strips raw HTML from the model output' do
      html = helper.skipper_markdown('hi <script>alert(1)</script> <img src=x onerror=alert(1)>')
      expect(html).not_to include('<script')
      expect(html).not_to include('<img')
      expect(html).not_to include('onerror')
    end

    it 'does not render links' do
      html = helper.skipper_markdown('see [here](https://example.com) or https://example.com')
      expect(html).not_to include('<a ')
    end

    it 'handles nil' do
      expect(helper.skipper_markdown(nil)).to eq('')
    end
  end
end
