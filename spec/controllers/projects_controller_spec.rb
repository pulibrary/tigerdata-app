# frozen_string_literal: true

require "rails_helper"

RSpec.describe ProjectsController, type: ["controller", "feature"] do
  let!(:sponsor_and_data_manager) { FactoryBot.create(:sponsor_and_data_manager, uid: "tigerdatatester", mediaflux_session: SystemUser.mediaflux_session) }
  let(:project_request) { FactoryBot.create(:request_project, data_manager: sponsor_and_data_manager.uid, data_sponsor: sponsor_and_data_manager.uid) }
  let(:project) { project_request.approve(sponsor_and_data_manager) }
  let(:project_metadata) { ProjectMetadata.new(project) }

  before do
    Affiliation.load_from_file(Rails.root.join("spec", "fixtures", "departments.csv"))
  end

  describe "#details" do
    context "not signed in" do
      it "renders an error when requesting json" do
        get :details, params: { id: project.id, format: :json }
        expect(response.content_type).to eq("application/json; charset=utf-8")
        expect(response.body).to eq("{\"error\":\"You need to sign in or sign up before continuing.\"}")
      end
    end

    context "a signed in user" do
      let(:researcher_user) { FactoryBot.create(:user) }

      before do
        sign_in researcher_user
      end

      it "redirects to the root when the user does not have access" do
        get :details, params: { id: project.id, format: :json }
        expect(response).to redirect_to "http://test.host/dashboard"
      end

      context "a user who has project access" do
        let(:researcher_user) { User.find_by(uid: project_metadata.data_sponsor) }

        it "renders the project metadata as json" do
          get :details, params: { id: project.id, format: :json }
          expect(response.content_type).to eq("application/json; charset=utf-8")
          project.reload # reload is required for these to match as details will load the latest data out of mediaflux
          expect(JSON.parse(response.body)).to eq(project.reload.metadata_json)
        end

        it "shows affiliation code as being saved to the project" do
          get :details, params: { id: project.id, format: :json }
          expect(JSON.parse(response.body)["departments"]).to include("RDSS").or(include("RC"))
        end

        it "renders the project metadata as xml", :integration do
          request = FactoryBot.create(:request_project)
          project = request.approve(sponsor_and_data_manager)
          project_metadata = ProjectMetadata.new(project)
          get :details, params: { id: project.id, format: :xml }
          expect(response.content_type).to eq("application/xml; charset=utf-8")
          xml_doc = Nokogiri::XML(response.body)
          expect(xml_doc.xpath("/resource/title").text).to eq project_metadata.title
          expect(xml_doc.xpath("/resource/projectDirectory/projectDirectoryPath").text).to eq project_metadata.project_directory
          expect(xml_doc.xpath("/resource/description").text).to eq project_metadata.description
          expect(xml_doc.xpath("/resource/dataSponsor/@userID").text).to eq project_metadata.data_sponsor
          expect(xml_doc.xpath("/resource/dataManager/@userID").text).to eq project_metadata.data_manager
          expect(xml_doc.xpath("/resource/projectID").text).to eq project_metadata.project_id
        end

        context "when rendering the project metadata as html" do
          # Views are stubbed by default for rspec-rails
          # https://rspec.info/features/6-0/rspec-rails/controller-specs/isolation-from-views/
          render_views
          let!(:project) do
            request = FactoryBot.create(:request_project, project_title: "project 111", data_manager: sponsor_and_data_manager.uid, data_sponsor: sponsor_and_data_manager.uid,
                                                          departments: [{ "code" => "77777", "name" => "RDSS-Research Data and Scholarship Services" }])
            request.approve(sponsor_and_data_manager)
          end

          before do
            sign_in(sponsor_and_data_manager)
          end

          it "shows the affiliation name (instead the internal code) on the project show views" do
            get :details, params: { id: project.id }
            expect(response).to render_template("details")
            expect(response.body).to have_text("Astrophysical Sciences")
              .or(have_text("High Performance Computing"))
              .or(have_text("Research Data and Scholarship Services"))
              .or(have_text("Princeton Research Data Service"))
              .or(have_text("Princeton Plasma Physics Laboratory"))
          end
        end
      end
    end
  end

  describe "#index" do
    it "redirects to signin" do
      get :index
      expect(response).to redirect_to "http://test.host/sign_in"
    end

    context "a signed in user" do
      let(:researcher_user) { FactoryBot.create(:user) }

      before do
        sign_in researcher_user
      end

      it "redirects to root" do
        get :index
        expect(response).to redirect_to "http://test.host/dashboard"
      end
    end

    context "a signed in sysadmin user" do
      let(:request1) { FactoryBot.create(:request_project, project_title: "soda pop", data_sponsor: sponsor_and_data_manager.uid) }
      let(:request2) { FactoryBot.create(:request_project, project_title: "orange pop", data_sponsor: sponsor_and_data_manager.uid) }
      let(:request3) { FactoryBot.create(:request_project, project_title: "grape soda", data_sponsor: sponsor_and_data_manager.uid) }

      let!(:project1) { create_project_in_mediaflux(request: request1, current_user: sponsor_and_data_manager) }
      let!(:project2) { create_project_in_mediaflux(request: request2, current_user: sponsor_and_data_manager) }
      let!(:project3) { create_project_in_mediaflux(request: request3, current_user: sponsor_and_data_manager) }

      let!(:sponsor_and_data_manager) { FactoryBot.create(:sponsor_and_data_manager, sysadmin: true, uid: "tigerdatatester", mediaflux_session: SystemUser.mediaflux_session) }

      before do
        sign_in sponsor_and_data_manager
      end

      after do
        Mediaflux::AssetDestroyRequest.new(session_token: sponsor_and_data_manager.mediaflux_session, collection: project1.mediaflux_id, members: true).resolve
        Mediaflux::AssetDestroyRequest.new(session_token: sponsor_and_data_manager.mediaflux_session, collection: project2.mediaflux_id, members: true).resolve
        Mediaflux::AssetDestroyRequest.new(session_token: sponsor_and_data_manager.mediaflux_session, collection: project3.mediaflux_id, members: true).resolve
      end

      it "Shows all the project" do
        get :index
        expect(response).to render_template("index")
        expect(assigns[:project_presenters].count).to eq(3)
        expect(assigns[:project_presenters].map(&:id)).to include project1.id
        expect(assigns[:project_presenters].map(&:id)).to include project2.id
        expect(assigns[:project_presenters].map(&:id)).to include project3.id
      end

      it "Shows the queried project(s)" do
        get :index, params: { title_query: "orange pop" }
        expect(response).to render_template("index")
        expect(assigns[:project_presenters].first.id).to eq(project2.id)

        # doing a second search in one test so we do not have to setup all the projects yet another time
        get :index, params: { title_query: "*soda*" }
        expect(response).to render_template("index")
        expect(assigns[:project_presenters].count).to eq(2)
        expect(assigns[:project_presenters].map(&:id)).to include project1.id
        expect(assigns[:project_presenters].map(&:id)).not_to include project2.id
        expect(assigns[:project_presenters].map(&:id)).to include project3.id
      end
    end
  end

  describe "#list_contents" do
    include ActiveJob::TestHelper

    it "renders an error when requesting json" do
      get :list_contents, params: { id: project.id, format: :json }
      expect(response.content_type).to eq("application/json; charset=utf-8")
      expect(response.body).to eq("{\"error\":\"You need to sign in or sign up before continuing.\"}")
    end

    context "a signed in user" do
      let(:researcher_user) { FactoryBot.create(:user) }

      before do
        sign_in researcher_user
      end

      it "redirects to the root when the user does not have access" do
        get :list_contents, params: { id: project.id, format: :json }
        expect(response).to redirect_to "http://test.host/dashboard"
      end
    end

    context "a user with access" do
      let(:researcher_user) { User.find_by(uid: project_metadata.data_manager) }

      before do
        sign_in researcher_user
      end

      it "does not enqueue a job when the mediaflux session is the system account" do
        get :list_contents, params: { id: project.id, format: :json }
        expect(enqueued_jobs.size).to eq(0)
        expect(response).to have_http_status(:unauthorized)
        expect(JSON.parse(response.body)["redirect"]).to include("/mediaflux_passthru")
      end

      context "with a mediaflux user session" do
        before do
          session[:mediaflux_session] = SystemUser.mediaflux_session
          session[:active_web_user] = true
        end

        it "enqueues a job and tells the user" do
          get :list_contents, params: { id: project.id, format: :json }
          expect(enqueued_jobs.size).to eq(1)
          expect(response.content_type).to eq("application/json; charset=utf-8")
          expect(response.body).to eq("{\"message\":\"File list for \\\"#{project_metadata.title}\\\" is being generated in the background. " \
                                      "A link to the downloadable file list will be available in the \\\"Recent Activity\\\" section " \
                                      "of your dashboard when it is available. You may safely navigate away from this page or close this tab.\"}")
        end

        context "when the job fails" do
          before do
            allow(ProjectJobService).to receive(:new).and_raise(StandardError, "something went wrong")
          end

          it "returns an error message" do
            get :list_contents, params: { id: project.id, format: :json }
            expect(response.content_type).to eq("application/json; charset=utf-8")
            expect(response.body).to eq("{\"message\":\"Document list could not be generated.\"}")
          end
        end
      end
    end
  end

  describe "#content" do
    it "renders an error when requesting json" do
      get :show, params: { id: project.id, format: :json }
      expect(response.content_type).to eq("application/json; charset=utf-8")
      expect(response.body).to eq("{\"error\":\"You need to sign in or sign up before continuing.\"}")
    end

    context "a signed in user" do
      let(:researcher_user) { FactoryBot.create(:user) }

      before do
        sign_in researcher_user
      end

      it "redirects to the root when the user does not have access" do
        get :show, params: { id: project.id }
        expect(response).to redirect_to "http://test.host/dashboard"
      end

      context "a user who has project access" do
        let(:researcher_user) { User.find_by(uid: project_metadata.data_sponsor) }

        context "with views rendered" do
          render_views

          it "loads the files from mediaflux" do
            allow(Mediaflux::QueryRequest).to receive(:new).and_call_original

            get :show, params: { id: project.id }

            expect(Mediaflux::QueryRequest).to have_received(:new)
          end
        end

        it "lazy loads the files from mediaflux later" do
          allow(Mediaflux::QueryRequest).to receive(:new).and_call_original

          get :show, params: { id: project.id }

          expect(Mediaflux::QueryRequest).not_to have_received(:new)
          expect(response.body).to eq("")
        end

        context "the project is saved to mediaflux", connect_to_mediaflux: true, integration: true do
          let(:project) do
            request = FactoryBot.create(:request_project)
            project = request.approve(sponsor_and_data_manager)
            project
          end

          context "with views rendered" do
            render_views
            it "runs a query" do
              sign_in sponsor_and_data_manager
              allow(Mediaflux::QueryRequest).to receive(:new).and_call_original

              get :show, params: { id: project.id }

              expect(Mediaflux::QueryRequest).to have_received(:new)
            end
          end

          context "the session expires for an active web user" do
            let(:original_session) { SystemUser.mediaflux_session }

            before do
              allow_any_instance_of(ActionController::TestSession).to receive(:[]).and_call_original
              allow_any_instance_of(ActionController::TestSession).to receive(:[]).with(:mediaflux_session).and_return(original_session)
              allow_any_instance_of(ActionController::TestSession).to receive(:[]).with(:active_web_user).and_return(true)
            end

            it "gets a new session if the session expires" do
              Mediaflux::LogoutRequest.new(session_token: original_session).resolve

              get :show, params: { id: project.id }

              expect(response).to redirect_to "http://test.host/mediaflux_passthru?path=%2Fprojects%2F#{project.id}"
            end
          end

          context "the session expires for the system user" do
            let(:original_session) { SystemUser.mediaflux_session }

            before do
              allow_any_instance_of(ActionController::TestSession).to receive(:[]).and_call_original
              allow_any_instance_of(ActionController::TestSession).to receive(:[]).with(:mediaflux_session).and_return(original_session)
              allow_any_instance_of(ActionController::TestSession).to receive(:[]).with(:active_web_user).and_return(false)
            end

            it "gets a new session if the session expires" do
              Mediaflux::LogoutRequest.new(session_token: original_session).resolve

              expect { get :show, params: { id: project.id } }.to raise_error(Mediaflux::SessionExpired, /Session expired for token/)
            end
          end

          context "the system user password is bad" do
            before do
              @original_pass = Rails.configuration.mediaflux["api_password"]
            end

            after do
              Rails.configuration.mediaflux["api_password"] = @original_pass
            end

            it "gets a new session if the session expires" do
              Rails.configuration.mediaflux["api_password"] = "badpass"
              expect do
                get :show, params: { id: project.id }
              end.to raise_error(Mediaflux::SessionError)
            end
          end
        end
      end
    end
  end

  describe "#directory_listing" do
    it "renders an error when requesting json" do
      get :directory_listing, params: { id: project.id, format: :json }
      expect(response.content_type).to eq("application/json; charset=utf-8")
      expect(response.body).to eq("{\"error\":\"You need to sign in or sign up before continuing.\"}")
    end

    context "a signed in user" do
      let(:researcher_user) { FactoryBot.create(:user) }

      before do
        sign_in researcher_user
      end

      it "redirects to the root when the user does not have access" do
        get :directory_listing, params: { id: project.id, format: :json }
        expect(response).to redirect_to dashboard_path
      end
    end

    context "a user with access" do
      let(:researcher_user) { User.find_by(uid: project_metadata.data_manager) }

      before do
        sign_in researcher_user
      end

      it "does not list files when the mediaflux session is the system account" do
        get :directory_listing, params: { id: project.id, format: :json }
        expect(response).to have_http_status(:unauthorized)
        expect(JSON.parse(response.body)["redirect"]).to include("/mediaflux_passthru")
      end

      context "with a mediaflux user session" do
        before do
          session[:mediaflux_session] = SystemUser.mediaflux_session
          session[:active_web_user] = true
        end

        it "returns the directory listing as json" do
          get :directory_listing, params: { id: project.id, format: :json }

          expect(response.content_type).to eq("application/json; charset=utf-8")
          response_json = JSON.parse(response.body)
          expect(response_json["currentPathId"]).to eq(project.mediaflux_id)
          expect(response_json["files"]).to eq([])
        end

        context "a project with files in mediaflux", integration: true do
          let(:project) { test_project_from_path("/princeton/tigerdata/RDSS/Query/BProject") }

          it "returns the top level directory listing as json" do
            get :directory_listing, params: { id: project.id, format: :json }

            expect(response.content_type).to eq("application/json; charset=utf-8")
            response_json = JSON.parse(response.body)
            expect(response_json["currentPathId"]).to eq(project.mediaflux_id)
            expect(response_json["files"].count).to eq(6)
            expect(response_json["files"].count { |f| f["collection"] }).to eq(1)
            expect(response_json["files"].first["name"]).to eq("A0")
            expect(response_json["files"].last["name"]).to eq("parent_1")

            get :directory_listing, params: { id: project.id, format: :json, pathid: response_json["files"].last["id"] }

            expect(response.content_type).to eq("application/json; charset=utf-8")
            subfolder_response = JSON.parse(response.body)
            expect(subfolder_response["currentPathId"]).to eq(response_json["files"].last["id"].to_i)
            subfolder_files = subfolder_response["files"]
            expect(subfolder_files.count { |f| f["collection"] }).to eq(2)
            expect(subfolder_files.count).to eq(17)
            expect(subfolder_files.first["name"]).to eq("A0")
            expect(subfolder_files.last["name"]).to eq("child_2")
          end
        end

        context "when mediaflux returns an error" do
          let(:project) { FactoryBot.create(:project, mediaflux_id: -12_345) }

          it "returns the error message as json" do
            researcher_user.sysadmin = true
            researcher_user.save

            get :directory_listing, params: { id: project.id, format: :json }

            expect(response.content_type).to eq("application/json; charset=utf-8")
            response_json = JSON.parse(response.body)
            expect(response_json["error"]).to include("call to service 'asset.query' failed")
          end
        end
      end
    end
  end

  describe "#show_mediaflux" do
    it "renders an error when requesting json" do
      get :show_mediaflux, params: { id: project.id, format: :json }
      expect(response.content_type).to eq("application/json; charset=utf-8")
      expect(response.body).to eq("{\"error\":\"You need to sign in or sign up before continuing.\"}")
    end

    context "a signed in user" do
      let(:researcher_user) { FactoryBot.create(:user) }

      before do
        sign_in researcher_user
      end

      it "redirects to the root when the user does not have access" do
        get :list_contents, params: { id: project.id, format: :json }
        expect(response).to redirect_to dashboard_path
      end
    end

    context "a user with access" do
      let(:researcher_user) { User.find_by(uid: project_metadata.data_manager) }

      before do
        sign_in researcher_user
      end

      it "renders the Mediaflux metadata as xml", :integration do
        request = FactoryBot.create(:request_project)
        project = request.approve(sponsor_and_data_manager)
        project_metadata = ProjectMetadata.new(project)

        get :show_mediaflux, params: { id: project.id, format: :xml }
        expect(response.content_type).to eq("application/xml; charset=utf-8")
        xml_doc = Nokogiri::XML(response.body)
        expect(xml_doc.xpath("/meta//Title").text).to eq project_metadata.title
        expect(xml_doc.xpath("/meta//ProjectDirectory").text).to eq project_metadata.project_directory
        expect(xml_doc.xpath("/meta//Description").text).to eq project_metadata.description
        expect(xml_doc.xpath("/meta//DataSponsor").text).to eq project_metadata.data_sponsor
        expect(xml_doc.xpath("/meta//DataManager").text).to eq project_metadata.data_manager
        expect(xml_doc.xpath("/meta//ProjectID").text).to eq project_metadata.project_id
      end

      context "when rescuing a mediaflux error" do
        let(:project) { FactoryBot.create(:project, mediaflux_id: -12_345) }

        it "returns the error message as json" do
          get :show_mediaflux, params: { id: project.id, format: :json }

          expect(response.content_type).to eq("application/json; charset=utf-8")
          response_json = JSON.parse(response.body)
          expect(response_json["error"]).to include("Error fetching Mediaflux XML for this project")
        end
      end
    end
  end

  describe "#file_list_download" do
    let(:researcher_user) { FactoryBot.create(:user) }
    let(:inventory_request_request) do
      FileInventoryRequest.create(
        user_id: researcher_user.id,
        project_id: project.id,
        job_id: "ccbb63c0-a8cd-47b7-8445-5d85e9c80977",
        state: InventoryRequest::COMPLETED,
        request_details: {
          project_title: project_metadata.title,
          file_size: 1_000_000,
          output_file: Rails.root.join("spec", "fixtures", "files", "project_report.csv").to_s
        },
        completion_time: Time.current.in_time_zone("America/New_York")
      )
    end

    it "redirects to the sign in page" do
      get :file_list_download, params: { job_id: inventory_request_request.job_id }
      expect(response).to redirect_to "http://test.host/sign_in"
    end

    context "a signed in user" do
      before do
        sign_in researcher_user
      end

      it "redirects to the root when the user does not have access" do
        get :file_list_download, params: { job_id: inventory_request_request.job_id }
        expect(response).to redirect_to dashboard_path
      end
    end

    context "a user with access" do
      let(:researcher_user) { User.find_by(uid: project_metadata.data_manager) }

      before do
        sign_in researcher_user
      end

      it "returns the file listing as an attachment" do
        Timecop.freeze(Time.current.in_time_zone("America/New_York")) do
          get :file_list_download, params: { job_id: inventory_request_request.job_id }
          expect(response.content_type).to eq("text/plain")
          expect(response.headers["Content-Disposition"]).to include("attachment; filename=\"filelist-10.34770-tbd-#{Time.current.in_time_zone('America/New_York').strftime('%Y-%m-%d-%H-%M')}.csv\"")
          expect(response.body).to eq(File.read(inventory_request_request.output_file))
        end
      end

      it "does not send another user's file list" do
        inventory_request_request.update!(user_id: FactoryBot.create(:user).id)
        get :file_list_download, params: { job_id: inventory_request_request.job_id }
        expect(response).to redirect_to dashboard_path
      end

      context "when the job_id is invalid" do
        it "redirects to the root" do
          get :file_list_download, params: { job_id: "invalid-job-id" }
          expect(response).to redirect_to "/"
        end
      end
    end
  end

  describe "#send_storage_increase_request" do
    include ActiveJob::TestHelper

    let(:stale_capacity) do
      { size: { requested: 500_000.0, approved: 500_000.0 }, unit: { requested: "GB", approved: "GB" } }.with_indifferent_access
    end
    let(:project) do
      FactoryBot.create(
        :project,
        mediaflux_id: 42,
        data_sponsor: sponsor_and_data_manager.uid,
        data_manager: sponsor_and_data_manager.uid,
        storage_capacity: stale_capacity
      )
    end
    let(:quota_info) do
      {
        quota_allocation: 850_000_000_000_000,
        quota_allocation_human: "850 TB",
        quota_used: 1,
        quota_used_human: "1 GB",
        project_files: 1,
        project_files_human: "1 GB",
        recycle_bin: 0,
        recycle_bin_human: "0 bytes",
        old_versions: 0,
        old_versions_human: "0 bytes"
      }
    end

    before do
      sign_in sponsor_and_data_manager
      quota_request = instance_double(Mediaflux::ProjectQuotaRequest, quota: quota_info, error?: false)
      allow(Mediaflux::ProjectQuotaRequest).to receive(:new).and_return(quota_request)
    end

    it "refreshes portal JSON from Mediaflux so the email uses the live quota" do
      perform_enqueued_jobs do
        post :send_storage_increase_request, params: {
          project_id: project.id,
          requested_capacity: "900 TB",
          justification: "Need more space",
          growth_expectation: "Steady",
          date_needed: "2026-09-01"
        }
      end

      expect(response).to have_http_status(:no_content).or have_http_status(:ok)

      project.reload
      expect(project.metadata_json["storage_capacity"]["size"]["approved"]).to eq(850)
      expect(project.metadata_json["storage_capacity"]["unit"]["approved"]).to eq("TB")

      mail = ActionMailer::Base.deliveries.last
      html_body = mail.html_part.body.to_s
      expect(html_body).to include("Current Storage Capacity: 850 TB")
      expect(html_body).not_to include("500000")
    end

    context "when an error occurs" do
      before do
        allow(Mediaflux::ProjectQuotaRequest).to receive(:new).and_raise(StandardError, "something went wrong")
      end

      it "returns an error message" do
        post :send_storage_increase_request, params: {
          project_id: project.id,
          requested_capacity: "900 TB",
          justification: "Need more space",
          growth_expectation: "Steady",
          date_needed: "2026-09-01"
        }

        expect(response.content_type).to eq("application/json; charset=utf-8")
        expect(response.body).to include("something went wrong")
      end
    end
  end

  describe "#send_globus_access_request" do
    include ActiveJob::TestHelper

    let(:project) do
      FactoryBot.create(
        :project,
        mediaflux_id: 42,
        data_sponsor: sponsor_and_data_manager.uid,
        data_manager: sponsor_and_data_manager.uid
      )
    end

    before do
      sign_in sponsor_and_data_manager
    end

    it "sends the email" do
      perform_enqueued_jobs do
        post :send_globus_access_request, params: {
          project_id: project.id
        }
      end

      expect(response).to have_http_status(:no_content).or have_http_status(:ok)

      mail = ActionMailer::Base.deliveries.last
      html_body = mail.html_part.body.to_s
      expect(html_body).to include("A Globus connection request has been created and is ready for review")
    end

    context "when an error occurs" do
      before do
        allow(TigerdataMailer).to receive(:with).and_raise(StandardError, "something went wrong")
      end

      it "returns an error message" do
        post :send_globus_access_request, params: {
          project_id: project.id
        }

        expect(response.content_type).to eq("application/json; charset=utf-8")
        expect(response.body).to eq("{\"error\":\"something went wrong\"}")
      end
    end
  end
end
