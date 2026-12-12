# frozen_string_literal: true

require 'rails_helper'

# The behaviour specs for these limits read the constants, so they would still
# pass if a constant were quietly loosened. This file pins the literal values:
# changing one means editing this spec in the same diff, on purpose.
# See docs/engineering_principles.md.
RSpec.describe 'Pinned values' do
  it 'keeps the Skipper prompt caps (AI spend, docs/azure_cost_controls.md)' do
    expect(AiController::GUEST_PROMPT_LIMIT).to eq(3)
    expect(AiController::USER_PROMPT_LIMIT).to eq(10)
    expect(AiController::GLOBAL_DAILY_PROMPT_LIMIT).to eq(1_000)
    expect(AiController::MAX_HISTORY_MESSAGES).to eq(6)
  end

  it 'keeps the rounding that hides exact spot coordinates from non-owners' do
    expect(Spot::APPROX_LOCATION_PRECISION).to eq(2)
  end
end
