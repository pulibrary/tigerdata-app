# frozen_string_literal: true

require "rails_helper"

RSpec.describe Mediaflux::ClientLogonRequest, connect_to_mediaflux: true, type: :model do
  subject(:request) { described_class.new }

  let(:user) { FactoryBot.create(:user, mediaflux_session: SystemUser.mediaflux_session) }
  let(:session_token) { user.mediaflux_session }
  let(:mediaflux_url) { Mediaflux::Request.uri.to_s }

  describe "#session_token" do
    it "authenticates and stores the session token" do
      expect(request.session_token).not_to be_blank

      expect(a_request(:post, mediaflux_url).with do |req|
        # req.body.include?("<service name=\"system.logon\"")
        req.body.include?("<args><provider>princeton-entra</provider>")
      end).to have_been_made.at_least_once

      assert_not_requested(:post, mediaflux_url,
                           body: /<token>/)
    end
  end
end
