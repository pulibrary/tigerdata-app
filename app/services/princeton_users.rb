# frozen_string_literal: true

class PrincetonUsers
  CHARS_AND_NUMS = ('a'..'z').to_a + (0..9).to_a + ['-']

  # RESEARCH_COMPUTING_USERS are required because they come as users in the
  # the default projects in the Mediaflux in our Docker image.
  RESEARCH_COMPUTING_USERS = %w[cbentler az3007 md1908 knight].freeze
  RDSS_DEVELOPERS = %w[bs3097 jrg5 cac9 rl3667 kl37 pp9425 jh6441].freeze
  TESTING_USERS = %w[tigerdatatester libtigerdatadev mjc12].freeze
  INACTIVE_ACCOUNT_CODE = "66050"

  KNOWN_DUPLICATES = %w[oldadministrator].freeze

  class << self
    # Returns a list of Users that match the given query
    def user_list_query(query)
      tokens = query.downcase.strip.split(/[^a-zA-Z\d]/).compact_blank
      return [] if tokens.count == 0
      if (tokens.count == 1)
        # if I have a single token I might be trying a uid search, so put all the uid matches at the top
        uid_query(tokens[0]) | name_query(tokens)
      else
        name_query(tokens)
      end.map { |user| { uid: user.uid, name: user.display_name, display_name: user.display_name_safe } }
    end

    def uid_query(token)
      order_sql = User.sanitize_sql_for_order("LENGTH(uid)-LENGTH('#{token}')")
      search_token = User.sanitize_sql_like(token) + '%'
      User.where("(uid like ?)", search_token).order(Arel.sql(order_sql)).order(:uid)
    end

    def name_query(tokens)
      tokens.inject(User.all) do |partial_query, token|
        search_token = '%' + User.sanitize_sql_like(token) + '%'
        partial_query.where("(LOWER(display_name) like ?) OR (LOWER(uid) like ?)", search_token, search_token)
      end.order(:given_name).order(:family_name)
    end

    def load_default_users
      default_users = RDSS_DEVELOPERS + RESEARCH_COMPUTING_USERS + TESTING_USERS
      default_users.each do |netid|
        create_user_from_ldap_by_uid(netid)
      rescue TigerData::LdapError
        raise TigerData::LdapError, "Unable to create user from LDAP. Are you connected to VPN?"
      end
    end

    # Creates users from LDAP data, starting with the given uid prefix.
    def create_users_from_ldap(current_uid_start: "", ldap_connection: default_ldap_connection)
      if ldap_connection.bind # check our connection to ldap with a bind
        CHARS_AND_NUMS.each do |char|
          filter = (~ Net::LDAP::Filter.eq("pustatus", "guest")) & Net::LDAP::Filter.eq("uid", "#{current_uid_start}#{char}*")
          people = ldap_connection.search(filter:, attributes: [:pudisplayname, :givenname, :sn, :uid, :edupersonprincipalname, :useraccountcontrol]);
          if ldap_connection.get_operation_result.message == "Success"
            people.each { |person| user_from_ldap(person) }
          else
            create_users_from_ldap(current_uid_start: "#{current_uid_start}#{char}", ldap_connection:)
          end
        end
      else
        msg = "Can not load user from ldap.  We can not connect!"
        Honeybadger.notify(msg)
        Rails.logger.warn(msg)
      end
    end

    def list_all_users_from_ldap(current_uid_start: "", ldap_connection: default_ldap_connection)
      if ldap_connection.bind # check our connection to ldap with a bind
        CHARS_AND_NUMS.each do |char|
          filter = ~ Net::LDAP::Filter.eq("pustatus", "guest") & Net::LDAP::Filter.eq("uid", "#{current_uid_start}#{char}*")
          people = ldap_connection.search(filter:, attributes: [:pudisplayname, :givenname, :sn, :uid, :edupersonprincipalname, :useraccountcontrol]);
          @inactive_users = []
          @users_list = []
          next unless ldap_connection.get_operation_result.message == "Success"
          # check if each user is active or inactive and return a list of inactive users
          @inactive_users << people.select { |person| check_for_inactive_ldap_entries(person) }
          @users_list = @inactive_users.first.map { |person| { uid: person[:uid].first, display_name: person[:pudisplayname].first, email: person[:edupersonprincipalname].first } }
          @users_list.select! { |user| user[:uid] != "libtigerdatadev" } # remove the test account from the list of inactive users
          @users_list.select! { |user| User.find_by_uid(user[:uid]) } # remove the test account from the list of inactive users
          return @users_list
        end
      else
        msg = "Can not load users from ldap.  We can not connect!"
        Honeybadger.notify(msg)
        Rails.logger.warn(msg)
      end
    end

    def create_user_from_ldap_by_uid(uid, ldap_connection: default_ldap_connection)
      filter = Net::LDAP::Filter.eq('uid', uid)
      person = ldap_connection.search(filter:, attributes: [:pudisplayname, :givenname, :sn, :uid, :edupersonprincipalname, :useraccountcontrol]);
      raise TigerData::LdapError, "No user with uid #{uid} found" if person.blank? || person.empty?
      raise TigerData::LdapError, "More than one user matches supplied uid: #{uid}" if person.length > 1
      user_from_ldap(person.first)
    end

    def delete_user_from_ldap_by_uid(uid, ldap_connection: default_ldap_connection)
      filter = Net::LDAP::Filter.eq('uid', uid)
      person = ldap_connection.search(filter:, attributes: [:pudisplayname, :givenname, :sn, :uid, :edupersonprincipalname, :useraccountcontrol]);
      raise TigerData::LdapError, "No user with uid #{uid} found" if person.blank? || person.empty?
      raise TigerData::LdapError, "More than one user matches supplied uid: #{uid}" if person.length > 1

      return unless check_for_inactive_ldap_entries(person.first)
      user = User.find_by(uid: uid)
      raise TigerData::LdapError, "No user with uid #{uid} found in database" if user.blank?
      return if user.nil?
      user.destroy!
    end

    # Creates or updates a User from an LDAP entry.
    # @param ldap_person [Net::LDAP::Entry] an LDAP entry representing a person
    # @return [User, nil] the created or updated User, or nil if the LDAP entry is missing a edupersonprincipalname
    def user_from_ldap(ldap_person)
      return if check_for_malformed_ldap_entries(ldap_person)
      uid = ldap_person[:uid].first.downcase
      current_entries = User.where(uid:)
      if current_entries.empty?
        User.create(uid:, display_name: ldap_person[:pudisplayname].first,
                    family_name: ldap_person[:sn].first, given_name: ldap_person[:givenname].first,
                    email: ldap_person[:edupersonprincipalname].first, provider: "cas")
      else
        user = current_entries.first
        if user.display_name.blank?
          user.display_name = ldap_person[:pudisplayname].first
          user.family_name = ldap_person[:sn].first
          user.given_name = ldap_person[:givenname].first
          user.provider = "cas"
          user.save
        end
        user
      end
    rescue ActiveRecord::RecordNotUnique => error
      msg = "Trying to create a duplicate user for uid: #{uid}, email: #{ldap_person[:edupersonprincipalname].first}"

      # there are some duplicates in the system that we know about and should not continue to notify each day
      Honeybadger.notify(msg) unless KNOWN_DUPLICATES.include?(uid)

      Rails.logger.warn(msg)
    end

    # If any required LDAP fields are missing, return true
    # @param ldap_person [Net::LDAP::Entry] an LDAP entry representing a person
    # @return [Boolean] true if the LDAP entry is missing required fields, false otherwise
    def check_for_malformed_ldap_entries(ldap_person)
      uid_blank = ldap_person[:uid].blank?
      edupersonprincipalname_blank = ldap_person[:edupersonprincipalname].blank?
      inactive_account = if ldap_person[:useraccountcontrol].first.nil? || ldap_person[:uid].first.nil?
                           true
                         elsif ldap_person[:uid].first.match?("libtigerdatadev") # The test account is listed as inactive, but we should not treat it as malformed
                           false
                         else
                           ldap_person[:useraccountcontrol].first.match?(INACTIVE_ACCOUNT_CODE)
                         end
      ### ADD CHECK FOR INACTIVE ACCOUNTS
      malformed = uid_blank || edupersonprincipalname_blank || inactive_account
      malformed
    end

    def check_for_inactive_ldap_entries(ldap_person)
      inactive_account = if ldap_person[:useraccountcontrol].first.nil? || ldap_person[:uid].first.nil?
                           true
                         elsif ldap_person[:uid].first.match?("libtigerdatadev") # The test account is listed as inactive, but we should not treat it as malformed
                           false
                         else
                           ldap_person[:useraccountcontrol].first.match?(INACTIVE_ACCOUNT_CODE)
                         end
      inactive_account
    end

    def default_ldap_connection
      @default_ldap_connection = Net::LDAP.new host: "pu.win.princeton.edu", base: "DC=pu,DC=win,DC=princeton,DC=edu", port: 636,
                                               encryption: {
                                                 method: :simple_tls,
                                                 tls_options: OpenSSL::SSL::SSLContext::DEFAULT_PARAMS
                                               },
                                               auth: { method: :simple, username: Rails.configuration.ldap.username, password: Rails.configuration.ldap.password }
    end
  end
end
