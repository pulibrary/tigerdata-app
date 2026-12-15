namespace :delete_users do
  desc "Delete users from LDAP"
  task :from_ldap, [:uid] => [:environment] do |_, args|
    uid = args[:uid]
    PrincetonUsers.delete_user_from_ldap_by_uid(uid)
  end

end
