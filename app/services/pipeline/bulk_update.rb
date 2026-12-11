module Pipeline
  # UPDATE ... FROM (VALUES ...) for many rows at once: one statement per batch
  # instead of one per record.
  module BulkUpdate
    def self.call(model, rows, types:)
      return if rows.empty?
      conn = model.connection
      cols = rows.first.keys - [:id]
      values = rows.map do |row|
        "(" + ([row[:id]] + cols.map { row[_1] }).map { conn.quote(_1) }.join(",") + ")"
      end
      casts = cols.map { |c| "#{conn.quote_column_name(c)} = v.#{conn.quote_column_name(c)}::#{types.fetch(c)}" }
      conn.execute(<<~SQL)
        UPDATE #{model.quoted_table_name} t SET #{casts.join(', ')}
        FROM (VALUES #{values.join(',')}) AS v(id, #{cols.map { conn.quote_column_name(_1) }.join(',')})
        WHERE t.id = v.id::bigint
      SQL
    end
  end
end
