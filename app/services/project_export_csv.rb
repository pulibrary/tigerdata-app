# frozen_string_literal: true

require "csv"

# Reads the CSV from tigerdata.project.export.generate.
#
# That service quotes title and description, and it does not double a
# quotation mark inside them. A strict CSV parser then ends the field at the
# inner quotation mark, and the next comma becomes a new column. The row tail
# is still sponsor,manager,"data users","department",projectID, so those two
# text fields can be recovered from it.
#
# A file that is already valid CSV is parsed with the CSV library. A later
# exporter that escapes quotation marks keeps working.
class ProjectExportCsv
  class ParseError < StandardError; end

  HEADER = "asset,path,creatorDomain,creatorUser,createdOn,quota,store,projectDirectory,title,description,dataSponsor,dataManager,dataUser,department,projectID"
  PREFIX_FIELDS = %w[asset path creatorDomain creatorUser createdOn quota store projectDirectory].freeze

  # title","description",sponsor,manager,"users","department",projectID
  TAIL = /
    (?<title>.*?)",
    "(?<description>.*?)
    ",(?<dataSponsor>[^",\n]*),(?<dataManager>[^",\n]*),
    "(?<dataUser>[^"]*)","(?<department>[^"]*)",
    (?<projectID>[^,\n]*)
  /mx

  def self.rows(csv_data)
    new(csv_data).rows
  end

  def initialize(csv_data)
    @text = normalize(csv_data)
  end

  def rows
    parsed = strict_table
    return parsed.map(&:to_h) if parsed

    unescaped_rows
  end

  private

  def normalize(csv_data)
    text = csv_data.is_a?(String) ? csv_data.dup : csv_data.read
    text.to_s.delete_prefix("\uFEFF").gsub("\r\n", "\n").tr("\r", "\n")
  end

  def strict_table
    table = CSV.parse(@text, headers: true)
    return unless table.headers.include?("description") && table.headers.include?("projectID")

    table
  rescue CSV::MalformedCSVError
    nil
  end

  def unescaped_rows
    header, body = @text.split("\n", 2)
    raise ParseError, "project export is missing its header" unless header == HEADER

    rows = []
    rest = body.to_s
    until rest.empty?
      rest = rest.delete_prefix("\n")
      break if rest.empty?

      row, rest = read_unescaped_row(rest)
      rows << row
    end
    rows
  end

  def read_unescaped_row(rest)
    prefix, cursor = read_prefix(rest)
    match = read_tail(rest, cursor)
    [row_from(prefix, match), rest[match.end(0)..]]
  end

  def read_prefix(rest)
    cursor = 0
    prefix = PREFIX_FIELDS.map do
      comma = rest.index(",", cursor)
      field = comma && rest[cursor...comma]
      invalid_prefix!(rest) if comma.nil? || field.include?("\n") || field.include?("\"")

      cursor = comma + 1
      field
    end
    [prefix, cursor]
  end

  def read_tail(rest, cursor)
    invalid_prefix!(rest) unless rest[cursor] == "\""

    match = TAIL.match(rest, cursor + 1)
    invalid_prefix!(rest) if match.nil? || match.begin(0) != cursor + 1
    match
  end

  def row_from(prefix, match)
    row = PREFIX_FIELDS.zip(prefix).to_h
    row["title"] = match[:title]
    row["description"] = match[:description]
    row["dataSponsor"] = match[:dataSponsor]
    row["dataManager"] = match[:dataManager]
    row["dataUser"] = match[:dataUser]
    row["department"] = match[:department]
    row["projectID"] = match[:projectID]
    row
  end

  def invalid_prefix!(rest)
    raise ParseError, "project export row did not match: #{rest[0, 120].inspect}"
  end
end
