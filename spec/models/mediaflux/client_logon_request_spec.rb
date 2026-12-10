# frozen_string_literal: true

require "rails_helper"

RSpec.describe Mediaflux::ClientLogonRequest, connect_to_mediaflux: true, type: :model do
  subject(:request) { described_class.new }

  let(:user) { FactoryBot.create(:user, mediaflux_session: SystemUser.mediaflux_session) }
  let(:mediaflux_url) { Mediaflux::Request.uri.to_s }

  describe "#session_token" do
    it "authenticates and stores the session token" do
      expect(request.error?).to be_falsey
      expect(request.redirect_url).to start_with("https://login.microsoftonline.com/")
    end

    it "sends the redirect url in the xml payload" do
      xml_payload = request.xml_payload
      expect(xml_payload).to include("http://localhost:3000/mediaflux-entra")
    end
  end
end
