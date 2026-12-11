# frozen_string_literal: true

require "rails_helper"

RSpec.describe HandleEntraCallback, type: :operation, integration: true do
  let(:access_token_entra) do
    OmniAuth::AuthHash.new(provider: "entra_id", uid: "<some really large random string>", credentials: nil,
                           info: { provider: "entra", first_name: "Entira", last_name: "User", full_name: "Entira User", email: "entira.user@example.edu" },
                           extra: { raw_info: { app_displayname: "pdc-describe-dev", email: "entira.user@example.edu", family_name: "User", given_name: "Entira", name: "Entira User",
                                                preferred_username: "entra_user@example.edu", unique_name: "entra_user@example.edu",
                                                # rest of the keys are present
                                                #  They are set to values I do not understand,
                                                #  so we don't care about them for this test
                                                acct: nil, acr: nil, acrs: nil, aio: nil, amr: nil, appid: nil, appidacr: nil, aud: nil, exp: nil,
                                                iat: nil, idtyp: nil, ipaddr: nil, iss: nil, nbf: nil, oid: nil, onprem_sid: nil, platf: nil,
                                                puid: nil, rh: nil, roles: nil, scp: nil, sid: nil, sub: nil, tenant_region_scope: nil, tid: nil,
                                                upn: nil, uti: nil, ver: nil, wids: nil, xms_acd: nil, xms_act_fct: nil, xms_ftd: nil, xms_idrel: nil,
                                                xms_pftexp: nil, xms_st: nil, xms_sub_fct: nil, xms_tcdt: nil, xms_tnt_fct: nil } })
  end

  let(:access_token_parse_error) do
    OmniAuth::AuthHash.new(provider: "entra_id", uid: "<some really large random string>", credentials: nil)
  end

  describe "#call" do
    it "sets the entra info on an existing user" do
      User.create!(uid: "entra_user@example.edu", email: "", given_name: "", family_name: "", display_name: "")
      result = described_class.new.call(access_token: access_token_entra)
      expect(result).to be_success
      result_hash = result.value!
      user = result_hash["user"]
      expect(user.email).to eq "entira.user@example.edu"
      expect(user.given_name).to eq "Entira"
      expect(user.family_name).to eq "User"
      expect(user.display_name).to eq "Entira User"
      expect(user.uid).to eq "entra_user@example.edu"
      url = result_hash["url"]
      expect(url).to start_with "https://login.microsoftonline.com/"
    end

    context "when the email is a princeton.edu email" do
      it "sets the uid to the local part of the email" do
        User.create!(uid: "entra_user", email: "entra_user@princeton.edu", given_name: "", family_name: "", display_name: "")
        access_token_entra.extra.raw_info.unique_name = "entra_user@princeton.edu"
        result = described_class.new.call(access_token: access_token_entra)
        expect(result).to be_success
        result_hash = result.value!
        user = result_hash["user"]
        expect(user.email).to eq "entira.user@example.edu"
        expect(user.given_name).to eq "Entira"
        expect(user.family_name).to eq "User"
        expect(user.display_name).to eq "Entira User"
        expect(user.uid).to eq "entra_user"
        url = result_hash["url"]
        expect(url).to start_with "https://login.microsoftonline.com/"
      end
    end

    context "Failure cases" do
      it "returns a failure for a nil access token" do
        result = described_class.new.call(access_token: nil)
        expect(result).not_to be_success
        expect(result.failure).to eq "Invalid access token.  Can not be blank"
      end

      it "returns a failure for a malformed access token" do
        result = described_class.new.call(access_token: access_token_parse_error)
        expect(result).not_to be_success
        expect(result.failure).to eq "Invalid access token.  Can not be blank"
      end

      it "returns a failure if the user is not already present in the system" do
        result = described_class.new.call(access_token: access_token_entra)
        expect(result).not_to be_success
        expect(result.failure).to eq "User with uid entra_user@example.edu not found"
      end

      it "returns a failure if the MediafluxClientLogon fails" do
        User.create!(uid: "entra_user@example.edu", email: "", given_name: "", family_name: "", display_name: "")
        mock_response = instance_double(Mediaflux::ClientLogonRequest, "error?": true, response_error: "error")
        allow(Mediaflux::ClientLogonRequest).to receive(:new).and_return(mock_response)

        result = described_class.new.call(access_token: access_token_entra)
        expect(result).not_to be_success
        expect(result.failure).to eq "Failed Mediaflux client logon. error"
      end
    end
  end
end
