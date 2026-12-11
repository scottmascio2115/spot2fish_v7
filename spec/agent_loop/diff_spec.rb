# frozen_string_literal: true

require 'spec_helper'
require_relative '../../script/agent_loop/diff'

RSpec.describe AgentLoop::Diff do
  let(:text) do
    <<~DIFF
      diff --git a/app/models/spot.rb b/app/models/spot.rb
      index 111..222 100644
      --- a/app/models/spot.rb
      +++ b/app/models/spot.rb
      @@ -10,0 +11,2 @@ class Spot
      +  def tide
      +  end
      @@ -20 +22 @@ class Spot
      --- old comment line starting with dashes
      +++ new line starting with plusses
      diff --git a/db/migrate/1_x.rb b/db/migrate/1_x.rb
      new file mode 100644
      --- /dev/null
      +++ b/db/migrate/1_x.rb
      @@ -0,0 +1,2 @@
      +# frozen_string_literal: true
      +class X; end
      diff --git a/old.rb b/old.rb
      deleted file mode 100644
      --- a/old.rb
      +++ /dev/null
      @@ -1 +0,0 @@
      -gone
    DIFF
  end

  subject(:diff) { described_class.new(text) }

  it 'records added lines with their new line numbers, including ones that look like headers' do
    spot = diff['app/models/spot.rb']
    expect(spot.added).to eq(11 => '  def tide', 12 => '  end', 22 => '++ new line starting with plusses')
    expect(spot.removed).to eq(['-- old comment line starting with dashes'])
    expect(spot.status).to eq(:modified)
  end

  it 'marks new and deleted files' do
    expect(diff['db/migrate/1_x.rb']).to be_new_file
    expect(diff['old.rb']).to be_deleted
    expect(diff.lines_changed).to eq(4 + 2 + 1)
  end
end
