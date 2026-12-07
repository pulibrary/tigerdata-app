# frozen_string_literal: true

require "rails_helper"

RSpec.describe ProjectImport do
  let(:csv_data) { file_fixture("project_report.csv").read }
  let(:subject) { described_class.new(csv_data) }

  describe "#run" do
    it "flags the missing users" do
      expect do
        output = subject.run
        expect(output[0]).to include("Error creating project for 4894926: Invalid netid: uid2 for role Data Manager")
        expect(output[1]).to include("Error creating project for 4894935: Invalid netid: uid1 for role Data Manager")
        expect(output[2]).to include("Error creating project for 4897938: Invalid netid: uid5 for role Data Manager")
      end.to change { Project.count }.by(0)
    end

    context "when all users exist" do
      before do
        FactoryBot.create(:user, uid: "uid1")
        FactoryBot.create(:user, uid: "uid2")
        FactoryBot.create(:user, uid: "uid3")
        FactoryBot.create(:user, uid: "uid4")
        FactoryBot.create(:user, uid: "uid5")
      end

      it "creates test data" do
        expect do
          output = subject.run
          expect(output[0]).to eq("Created project for 10.00000/1234-abcd")
          expect(output[1]).to eq("Created project for 10.00000/1234-efgh")

          # The quotation marks in this description parse, and the data user does not.
          expect(output[2]).to include("Error creating project for 4897938: Invalid netid: uid1;uid2 for role Data User Read Only")
        end.to change { Project.count }.by(2)
        project_metadata = ProjectMetadata.new(Project.first)
        expect(project_metadata.project_id).to eq("10.00000/1234-abcd")
        expect(project_metadata.description).to eq("Description of project \"lynchSample\" \\n")
        expect(project_metadata.data_sponsor).to eq("uid1")
        expect(project_metadata.data_manager).to eq("uid2")
        expect(project_metadata.data_user_read_only).to eq(["uid3", "uid4"])
        comma_project = Project.all.map { |project| ProjectMetadata.new(project) }.find { |metadata| metadata.project_id == "10.00000/1234-efgh" }
        expect(comma_project.description).to eq("Description, of project GeophysicsSample2 01014")
      end

      it "imports a description that contains a comma and a quotation mark" do
        csv_data = [
          ProjectExportCsv::HEADER,
          '3204314671,/princeton/tigerdata/quoted,princeton,tigerdataapp,13-Nov-2024 14:04:17,500000000000,data,//princeton/tigerdata/quoted,"Quoted title","Description of project "data-test", still",uid1,uid2,"uid3,uid4","23100",10.00000/quote-comma'
        ].join("\n")

        output = described_class.new(csv_data).run

        expect(output).to eq(["Created project for 10.00000/quote-comma"])
        project_metadata = ProjectMetadata.new(Project.last)
        expect(project_metadata.description).to eq('Description of project "data-test", still')
        expect(project_metadata.data_sponsor).to eq("uid1")
        expect(project_metadata.data_manager).to eq("uid2")
        expect(project_metadata.data_user_read_only).to eq(["uid3", "uid4"])
        expect(project_metadata.project_directory).to eq("/princeton/tigerdata/quoted")
      end

      it "only imports the projects once" do
        subject.run # import projects to test that a second run does nothing
        expect { subject.run }.to change { Project.count }.by(0)
      end

      context "input is a file" do
        let(:csv_data) { File.new(file_fixture("project_report.csv")) }

        it "can also read a file IO" do
          expect { subject.run }.to change { Project.count }.by(2)
        end
      end
    end
  end

  describe "##run_with_report" do
    let!(:sponsor_and_data_manager_user) { FactoryBot.create(:sponsor_and_data_manager, uid: "tigerdatatester", mediaflux_session: SystemUser.mediaflux_session) }
    let(:user) { FactoryBot.create(:sysadmin, mediaflux_session: SystemUser.mediaflux_session) }

    before do
      # Make sure we start with a clean slate
      namespace_to_clear = "princeton/tigerdataNS/rspec-importNS"
      Mediaflux::NamespaceDestroyRequest.new(session_token: SystemUser.mediaflux_session, namespace: namespace_to_clear, ignore_missing: true).destroy
    end

    it "creates projects for project in Mediaflux",
       :integration do
      # Create a project in Mediaflux...
      # (the rspec-import prefix is so that we don't ignore it just because it's a test project)
      new_project = create_project_in_mediaflux(current_user: user)
      project_metadata = ProjectMetadata.new(new_project)
      new_project_id = project_metadata.project_id

      # ...and delete it from the Rails database
      # (but it still exists in Mediaflux)
      new_project.destroy

      import_results = described_class.run_with_report(mediaflux_session: user.mediaflux_session)
      expect(import_results).to include("Created project for #{new_project_id}")
    end
  end
end
