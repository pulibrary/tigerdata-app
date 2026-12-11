# frozen_string_literal: true

# Converts the cas token into a user
class HandleEntraCallback < Dry::Operation
  def call(access_token:)
    uid = step parse_entra_uid(access_token)
    current_user = step existing_user(uid:)
    user = step user_from_token(uid:, current_user:, access_token:)
    url = step mediaflux_client_logon
    { "user" => user, "url" => url }
  end

  private

  def existing_user(uid:)
    user = User.find_by(uid: uid)
    if user.nil?
      return Failure("User with uid #{uid} not found")
    end
    Success(user)
  end

  def user_from_token(uid:, current_user:, access_token:)
    if current_user.given_name.blank?
      current_user.given_name = access_token.extra.raw_info.given_name || uid
      current_user.family_name = access_token.extra.raw_info.family_name || uid
      current_user.display_name = access_token.extra.raw_info.name || uid
      current_user.email = access_token.extra.raw_info.email
      current_user.save!
    end
    Success(current_user)
  end

  def parse_entra_uid(access_token)
    return Failure("Invalid access token.  Can not be blank") if access_token.nil? || access_token&.extra&.raw_info.nil?

    email = access_token.extra.raw_info.unique_name
    uid = email.split('@princeton.edu').first
    Success(uid)
  end

  def mediaflux_client_logon
    req = Mediaflux::ClientLogonRequest.new
    if req.error?
      Failure("Failed Mediaflux client logon. #{req.response_error}")
    else
      Success(req.redirect_url)
    end
  end
end
