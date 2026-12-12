# frozen_string_literal: true

require 'rails_helper'
require 'rake'

# `email:ios_announcement` had no spec, and the `email:feature_announcement`
# spec replaces FeatureAnnouncementBroadcast.run with a canned result. These
# invoke each task against real recipients with the real broadcast, mailer and
# template; only the SMTP session (the network boundary) is faked.
RSpec.describe 'email broadcast rake tasks' do
  before(:all) do
    Rails.application.load_tasks if Rake::Task.tasks.empty?
  end

  let(:smtp) { instance_double(Net::SMTP) }
  let(:sent) { [] }

  before do
    allow(Net::SMTP).to receive(:new).and_return(smtp)
    allow(smtp).to receive(:enable_starttls_auto)
    allow(smtp).to receive(:start).and_yield(smtp)
    allow(smtp).to receive(:send_message) do |encoded, from, recipients|
      sent << { mail: Mail.new(encoded), from: from, to: recipients }
    end
  end

  def invoke(task)
    task.reenable
    task.invoke
  end

  def recipients
    sent.flat_map { |message| message[:to] }
  end

  describe 'email:feature_announcement' do
    let(:task) { Rake::Task['email:feature_announcement'] }

    it 'sends one announcement to each enrolled member and nobody else' do
      create(:user, email: 'enrolled@example.com')
      create(:user, :not_email_enrolled, email: 'optedout@example.com')
      create(:user, :smoke_test, email: 'smoke@example.com')
      create(:user, :official, email: 'persona@example.com')

      expect { invoke(task) }.to output(/sent 1 member\(s\); 0 failed/).to_stdout

      expect(recipients).to eq(['enrolled@example.com'])
      expect(sent.first[:from]).to eq('scott@spot2fish.com')
      expect(sent.first[:mail].subject).to eq("🎣 What's new on Spot2Fish — meet your crew")
    end

    it 'sends nothing on a second run' do
      create_list(:user, 2)
      expect { invoke(task) }.to output(/sent 2 member\(s\); 0 failed/).to_stdout
      sent.clear

      expect { invoke(task) }.to output(/sent 0 member\(s\); 0 failed/).to_stdout

      expect(sent).to be_empty
    end

    it 'reports a failed recipient and retries only that one on the next run' do
      create(:user, email: 'ok@example.com')
      create(:user, email: 'bounce@example.com')
      attempts = 0
      allow(smtp).to receive(:send_message) do |encoded, from, to|
        attempts += 1 if to == ['bounce@example.com']
        raise Net::SMTPFatalError, '550 mailbox unavailable' if to == ['bounce@example.com'] && attempts == 1

        sent << { mail: Mail.new(encoded), from: from, to: to }
      end

      expect { invoke(task) }
        .to output(/sent 1 member\(s\); 1 failed/).to_stdout
        .and output(/bounce@example.com/).to_stderr
      expect(recipients).to eq(['ok@example.com'])

      expect { invoke(task) }.to output(/sent 1 member\(s\); 0 failed/).to_stdout
      expect(recipients).to eq(['ok@example.com', 'bounce@example.com'])
    end
  end

  describe 'email:ios_announcement' do
    let(:task) { Rake::Task['email:ios_announcement'] }

    it 'sends one announcement to each enrolled member and prospect and nobody else' do
      create(:user, email: 'member@example.com')
      create(:user, :not_email_enrolled, email: 'optedout@example.com')
      create(:user, :smoke_test, email: 'smoke@example.com')
      create(:email_prospect, email: 'lead@example.com')
      create(:email_prospect, email: 'unsubscribed@example.com', email_enrolled: false)

      expect { invoke(task) }.to output(/sent 2 recipient\(s\); 0 failed/).to_stdout

      expect(recipients).to contain_exactly('member@example.com', 'lead@example.com')
      expect(sent.map { |message| message[:mail].subject }.uniq)
        .to eq(['🎣 Spot2Fish is now on iPhone — get the app'])
    end

    it 'does not mail a prospect who is also a member twice, or one whose member account opted out' do
      create(:user, email: 'both@example.com')
      create(:email_prospect, email: 'Both@Example.com')
      create(:user, :not_email_enrolled, email: 'optedout@example.com')
      create(:email_prospect, email: 'optedout@example.com')

      expect { invoke(task) }.to output(/sent 1 recipient\(s\); 0 failed/).to_stdout

      expect(recipients).to eq(['both@example.com'])
    end

    it 'sends nothing on a second run' do
      create(:user)
      create(:email_prospect)
      expect { invoke(task) }.to output(/sent 2 recipient\(s\); 0 failed/).to_stdout
      sent.clear

      expect { invoke(task) }.to output(/sent 0 recipient\(s\); 0 failed/).to_stdout

      expect(sent).to be_empty
    end

    it 'does not consume the feature-announcement send for the same member' do
      member = create(:user)

      expect { invoke(task) }.to output(/sent 1 recipient/).to_stdout

      expect(member.reload.ios_announcement_sent_at).to be_present
      expect(member.feature_announcement_sent_at).to be_nil
    end
  end
end
