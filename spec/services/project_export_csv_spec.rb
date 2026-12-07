# frozen_string_literal: true

require "rails_helper"

RSpec.describe ProjectExportCsv do
  let(:fixture_csv) { file_fixture("project_report.csv").read }

  describe ".rows" do
    it "keeps a comma and a quotation mark inside the description" do
      rows = described_class.rows(fixture_csv)

      expect(rows[0]["description"]).to eq("Description of project \"lynchSample\" \\n")
      expect(rows[0]["dataSponsor"]).to eq("uid1")
      expect(rows[0]["projectID"]).to eq("10.00000/1234-abcd")

      expect(rows[1]["description"]).to eq("Description, of project GeophysicsSample2 01014")
      expect(rows[1]["dataSponsor"]).to eq("uid3")
      expect(rows[1]["projectID"]).to eq("10.00000/1234-efgh")

      expect(rows[2]["description"]).to eq("Description of project \"data-test 03857\" ,a dataset \\b")
      expect(rows[2]["dataSponsor"]).to eq("uid4")
      expect(rows[2]["dataManager"]).to eq("uid5")
      expect(rows[2]["dataUser"]).to eq("uid1;uid2")
      expect(rows[2]["projectID"]).to eq("10.00000/1234-ijkl")
    end

    it "keeps a newline inside the description" do
      csv = [
        described_class::HEADER,
        "9,/p,princeton,app,13-Nov-2024 14:04:17,5,data,//dir,\"Title\",\"line1\nline2, still \"quoted\"\",uid4,uid5,\"uid1\",\"23100\",10.1/abc"
      ].join("\n")

      row = described_class.rows(csv).first

      expect(row["description"]).to eq("line1\nline2, still \"quoted\"")
      expect(row["projectID"]).to eq("10.1/abc")
      expect(row["dataSponsor"]).to eq("uid4")
    end

    it "parses an export whose quotation marks are already escaped" do
      csv = CSV.generate do |generated|
        generated << described_class::HEADER.split(",")
        generated << [
          "9", "/p", "princeton", "app", "13-Nov-2024 14:04:17", "5", "data", "//dir",
          "Title", "say \"hello\", world", "uid4", "uid5", "uid1,uid2", "23100", "10.1/abc"
        ]
      end

      row = described_class.rows(csv).first

      expect(row["description"]).to eq('say "hello", world')
      expect(row["dataUser"]).to eq("uid1,uid2")
      expect(row["projectID"]).to eq("10.1/abc")
    end

    it "accepts Windows newlines from the export service" do
      rows = described_class.rows(fixture_csv.gsub("\n", "\r\n"))

      expect(rows.length).to eq(3)
      expect(rows[1]["description"]).to eq("Description, of project GeophysicsSample2 01014")
    end

    it "reports a row that is not a project export" do
      expect { described_class.rows("not,a,project,export\n1,2,3\n") }
        .to raise_error(described_class::ParseError, /did not match|missing its header/)
    end
  end
end
