# frozen_string_literal: true

require 'rails_helper'

# S2F-014: every email addressed to one member carries the signed one-click
# unsubscribe link (/unsubscribe?token=) in its footer plus the RFC 8058
# List-Unsubscribe headers, behind the signed_unsubscribe flag. A typed email
# (ApplicationMailer#unsubscribable(user, type:)) always carries them.
RSpec.describe ApplicationMailer, type: :mailer do
  let(:site) { Rails.configuration.x.mailer_site_url }
  let(:one_click) { 'List-Unsubscribe=One-Click' }

  # Each single-member email, keyed by name: [recipient, message].
  let(:mails) do
    member = create(:user)
    follow = create(:follow, followed: create(:user))
    post = create(:post, user: create(:user))
    comment = create(:comment, commentable: post)
    reported = create(:post, user: create(:user))
    {
      welcome: [member, WelcomeEmailer.send_welcome_email(member.id)],
      ai: [member, AiMailer.ai_email(member.id)],
      first_follower: [follow.followed, EngagementMailer.first_follower(follow.id)],
      new_comment: [post.user, EngagementMailer.new_comment(comment.id)],
      feature_announcement: [member, FeatureAnnouncementMailer.announce(member.id)],
      content_under_review: [reported.user, ReportMailer.content_under_review('Post', reported.id)],
      avatar_removed: [member, PhotoModerationMailer.avatar_removed(member.id)]
    }
  end

  def footer_link(mail)
    html = (mail.html_part || mail).body.decoded
    Nokogiri::HTML(html).css('a').find { |a| a.text.strip == 'Unsubscribe' }&.[]('href')
  end

  def query(url) = Rack::Utils.parse_query(URI.parse(url).query)

  it 'each single-member mailer carries the signed link and both headers' do
    mails.each do |name, (recipient, mail)|
      link = footer_link(mail)
      expect(link).to start_with("#{site}/unsubscribe?token="), "#{name}: #{link.inspect}"
      expect(query(link).keys).to eq(['token']), "#{name} has no type"
      expect(User.find_by_token_for(:unsubscribe, query(link)['token'])).to eq(recipient), name.to_s
      expect(mail['List-Unsubscribe'].value).to eq("<#{link}>"), name.to_s
      expect(mail['List-Unsubscribe-Post'].value).to eq(one_click), name.to_s
    end
  end

  it 'flag off keeps the old footer and no header' do
    allow(FeatureFlag).to receive(:enabled?).and_call_original
    allow(FeatureFlag).to receive(:enabled?).with(:signed_unsubscribe, anything).and_return(false)

    mails.each do |name, (_recipient, mail)|
      expect(footer_link(mail)).to eq("#{site}/email_enroll"), name.to_s
      expect(mail['List-Unsubscribe']).to be_nil, name.to_s
      expect(mail['List-Unsubscribe-Post']).to be_nil, name.to_s
    end
  end

  it 'asks the flag about the recipient' do
    member = create(:user)
    allow(FeatureFlag).to receive(:enabled?).and_call_original
    allow(FeatureFlag).to receive(:enabled?).with(:signed_unsubscribe, anything) { |_, user| user == member }

    expect(WelcomeEmailer.send_welcome_email(member.id)['List-Unsubscribe']).to be_present
    expect(WelcomeEmailer.send_welcome_email(create(:user).id)['List-Unsubscribe']).to be_nil
  end

  describe '#unsubscribable with a type' do
    # A stand-in for a typed email such as S2F-012's win-back.
    let(:typed_mailer) do
      Class.new(ApplicationMailer) do
        def self.name = 'TypedTestMailer'

        def reminder(user, type)
          @user = user
          unsubscribable(user, type: type)
          mail(to: user.email, subject: 'Typed') do |format|
            format.html { render html: "<a href=\"#{@unsubscribe_url}\">Unsubscribe</a>".html_safe } # rubocop:disable Rails/OutputSafety -- fixed test markup
          end
        end
      end
    end

    let(:member) { create(:user) }

    it 'a typed email always carries its typed link and headers' do
      [true, false].each do |flag_on|
        allow(FeatureFlag).to receive(:enabled?).with(:signed_unsubscribe, anything).and_return(flag_on)

        mail = typed_mailer.reminder(member, :winback)
        link = mail['List-Unsubscribe'].value.delete_prefix('<').delete_suffix('>')

        expect(link).to start_with("#{site}/unsubscribe?token="), "flag on: #{flag_on}"
        expect(query(link)['type']).to eq('winback')
        expect(User.find_by_token_for(:unsubscribe, query(link)['token'])).to eq(member)
        expect(mail['List-Unsubscribe-Post'].value).to eq(one_click)
        expect(footer_link(mail)).to eq(link)
      end
    end

    it 'rejects unknown types' do
      expect { typed_mailer.reminder(member, :newsletter).message }
        .to raise_error(ArgumentError, /unknown email type/)
    end
  end
end
