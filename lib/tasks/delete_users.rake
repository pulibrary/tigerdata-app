namespace :delete_users do
  desc "Delete users from LDAP"
  task from_ldap: :environment do
    count_before = User.count
    PrincetonUsers.create_users_from_ldap
    count_after = User.count
    puts "Create #{count_after - count_before} users from ldap"
  end
end
