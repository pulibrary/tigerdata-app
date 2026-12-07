# frozen_string_literal: true

require "rails_helper"

RSpec.describe FileInventoryJob, connect_to_mediaflux: true, integration: true do
  include ActiveJob::TestHelper

  let!(:sponsor_and_data_manager_user) { FactoryBot.create(:sponsor_and_data_manager, uid: "tigerdatatester", mediaflux_session: SystemUser.mediaflux_session) }
  let(:user) { FactoryBot.create(:user, mediaflux_session: SystemUser.mediaflux_session) }
  let(:project_in_mediaflux) do
    request = FactoryBot.create(:request_project)
    request.approve(sponsor_and_data_manager_user)
  end
  let(:project_metadata_in_mediaflux) { ProjectMetadata.new(project_in_mediaflux) }

  # Inventory must not run as the cached system account. These examples pass the real test
  # session, then point SystemUser at a different token so the job treats it as a user session.
  def perform_inventory_now(**kwargs)
    kwargs[:mediaflux_session] = user_session_distinct_from_system(kwargs[:mediaflux_session])
    described_class.perform_now(**kwargs)
  end

  def perform_inventory_later(**kwargs)
    kwargs[:mediaflux_session] = user_session_distinct_from_system(kwargs[:mediaflux_session])
    described_class.perform_later(**kwargs)
  end

  def user_session_distinct_from_system(session_id)
    system_session = SystemUser.mediaflux_session
    return session_id if session_id.blank? || session_id != system_session

    allow(SystemUser).to receive(:mediaflux_session).and_return("#{system_session}-system")
    session_id
  end

  describe "#perform_later" do
    it "creates a file inventory request attached to the user and the project" do
      expect(FileInventoryRequest.count).to be 0
      perform_enqueued_jobs do
        perform_inventory_later(user_id: user.id, project_id: project_in_mediaflux.id, mediaflux_session: user.mediaflux_session)
      end
      expect(FileInventoryRequest.count).to be 1
      file_inventory_request = FileInventoryRequest.first
      expect(file_inventory_request.state).to eq InventoryRequest::COMPLETED
    end
  end

  describe "#perform_now" do
    it "creates a file inventory request attached to the user and the project" do
      expect(FileInventoryRequest.count).to be 0
      perform_inventory_now(user_id: user.id, project_id: project_in_mediaflux.id, mediaflux_session: user.mediaflux_session)
      expect(FileInventoryRequest.count).to be 1
      file_inventory_request = FileInventoryRequest.first
      expect(file_inventory_request.state).to eq InventoryRequest::COMPLETED
    end

    it "saves the output to a file" do
      file_inventory_request = perform_inventory_now(user_id: user.id, project_id: project_in_mediaflux.id, mediaflux_session: user.mediaflux_session)
      output_file = Pathname.new(Rails.configuration.mediaflux["shared_files_location"]).join("#{file_inventory_request.job_id}.csv").to_s
      expect(File.exist?(output_file)).to be true
    end

    it "puts the file path into the file inventory request" do
      file_inventory_request = perform_inventory_now(user_id: user.id, project_id: project_in_mediaflux.id, mediaflux_session: user.mediaflux_session)
      output_file = Pathname.new(Rails.configuration.mediaflux["shared_files_location"]).join("#{file_inventory_request.job_id}.csv").to_s
      file_inventory_request = FileInventoryRequest.first
      expect(file_inventory_request.output_file).to eq(output_file)
    end

    it "puts the title into the file inventory request" do
      perform_inventory_now(user_id: user.id, project_id: project_in_mediaflux.id, mediaflux_session: user.mediaflux_session)
      file_inventory_request = FileInventoryRequest.first
      expect(file_inventory_request.request_details["project_title"]).to eq(project_metadata_in_mediaflux.title)
    end

    it "puts the completion time into the file inventory request" do
      perform_inventory_now(user_id: user.id, project_id: project_in_mediaflux.id, mediaflux_session: user.mediaflux_session)
      file_inventory_request = FileInventoryRequest.first
      expect(file_inventory_request.completion_time).to be_instance_of(ActiveSupport::TimeWithZone)
    end

    context "when the session is the system account" do
      it "fails the request and does not list files" do
        # The test cache does not store the system logon, so pin the token the job compares against.
        system_session = SystemUser.mediaflux_session
        allow(SystemUser).to receive(:mediaflux_session).and_return(system_session)
        allow(ProjectFileInventory).to receive(:new)
        described_class.perform_now(user_id: user.id, project_id: project_in_mediaflux.id, mediaflux_session: system_session)
        file_inventory_request = FileInventoryRequest.first
        expect(file_inventory_request.state).to eq "failed"
        expect(file_inventory_request.request_details["error"]).to eq("Mediaflux user session required")
        expect(ProjectFileInventory).not_to have_received(:new)
      end
    end

    context "when the session is missing" do
      it "fails the request and does not list files" do
        allow(ProjectFileInventory).to receive(:new)
        described_class.perform_now(user_id: user.id, project_id: project_in_mediaflux.id, mediaflux_session: nil)
        file_inventory_request = FileInventoryRequest.first
        expect(file_inventory_request.state).to eq "failed"
        expect(file_inventory_request.request_details["error"]).to eq("Mediaflux user session required")
        expect(ProjectFileInventory).not_to have_received(:new)
      end
    end

    context "when an invalid User ID is specified" do
      it "raises an error" do
        expect do
          described_class.perform_now(user_id: "invalid-id", project_id: project_in_mediaflux.id, mediaflux_session: user.mediaflux_session)
        end.to raise_error(ActiveRecord::RecordNotFound, /Couldn't find User/)
      end
    end

    context "when an ActiveRecord::StatementInvalid error occurs" do
      before do
        @error_count = 0
        allow_any_instance_of(FileInventoryRequest).to receive(:update).and_wrap_original do |original_method, *args|
          if @error_count == 0
            # Force an error the first time to make sure the retry is invoked in the code
            @error_count = 1
            raise ActiveRecord::StatementInvalid, "error"
          else
            original_method.call(*args)
          end
        end
      end

      it "it handles the retry for ActiveRecord::StatementInvalid exception" do
        perform_inventory_now(user_id: user.id, project_id: project_in_mediaflux.id, mediaflux_session: user.mediaflux_session)
        file_inventory_request = FileInventoryRequest.first
        expect(file_inventory_request.state).to eq "completed"
      end
    end

    context "when an Mediaflux::SessionExpired error occurs" do
      let(:file_inventory) { instance_double(ProjectFileInventory) }

      before do
        allow(ProjectFileInventory).to receive(:new).and_return(file_inventory)
        allow(file_inventory).to receive(:generate).and_raise(Mediaflux::SessionExpired)
      end

      it "it handles the Mediaflux::SessionExpired exception and fails the job" do
        perform_inventory_now(user_id: user.id, project_id: project_in_mediaflux.id, mediaflux_session: user.mediaflux_session)
        file_inventory_request = FileInventoryRequest.first
        expect(file_inventory_request.state).to eq "failed"
        expect(file_inventory_request.completion_time).to be_instance_of(ActiveSupport::TimeWithZone)
        expect(file_inventory_request.request_details["project_title"]).to eq(project_metadata_in_mediaflux.title)
        expect(file_inventory_request.request_details["error"]).to eq("Mediaflux session expired")
      end

      context "when an ActiveRecord::StatementInvalid error occurs" do
        before do
          @error_count = 0
          allow_any_instance_of(FileInventoryRequest).to receive(:update).and_wrap_original do |original_method, *args|
            if @error_count == 0
              # Force an error the first time to make sure the retry is invoked in the code
              @error_count = 1
              raise ActiveRecord::StatementInvalid, "error"
            else
              original_method.call(*args)
            end
          end
        end

        it "it handles the retry for ActiveRecord::StatementInvalid exception" do
          perform_inventory_now(user_id: user.id, project_id: project_in_mediaflux.id, mediaflux_session: user.mediaflux_session)
          file_inventory_request = FileInventoryRequest.first
          expect(file_inventory_request.state).to eq "failed"
          expect(file_inventory_request.completion_time).to be_instance_of(ActiveSupport::TimeWithZone)
          expect(file_inventory_request.request_details["project_title"]).to eq(project_metadata_in_mediaflux.title)
          expect(file_inventory_request.request_details["error"]).to eq("Mediaflux session expired")
        end
      end
    end
  end
end
