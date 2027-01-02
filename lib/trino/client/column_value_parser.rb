module Trino::Client
  class ColumnValueParser
    # A quoted identifier, in which a double quote is escaped by doubling it.
    QUOTED_NAME_REGEX = /"(?:[^"]|"")*"/

    # A row field is an optional name followed by a type. No type starts with the words excluded here,
    # so they tell that `interval day to second` and `timestamp with time zone` are types without a name.
    ROW_FIELD_REGEX = /\A(#{QUOTED_NAME_REGEX}|[^\s"(),]+) (?!(?:with|year|month|day|hour|minute|second)\b)(.+)\z/mi

    ROW_TOKEN_REGEX = /#{QUOTED_NAME_REGEX}|[(),]|[^"(),]+/

    attr_reader :name, :type, :scalar_parser

    def initialize(column, scalar_parser = nil)
      @name = column.name
      @type = column.type
      @scalar_parser = scalar_parser
    end

    # Public: Parse the value of a row's field by using its column's Trino type.
    # Trino types can be scalars like VARCHAR and TIMESTAMP or complex types
    # like ARRAY and ROW. ROW types are treated as objects.
    # An ARRAY column's type is an array of types as you'd expect. A ROW
    # column's type is a comma-separated list of space-separated (name, type) tuples.
    #
    # data - The value of a row's field. Can be a string, number, an array of those,
    #        or an arrays of arrays, etc.
    # dtype - The Trino type string of the column. See above explanation.
    #
    # Returns:
    # - The given value for strings and numbers
    # - A Time for timestamps
    # - A Hash of { field1 => value1, field2 => value2, ...etc } for row types
    # - An array of the above for array types
    def value(data, dtype = type)
      # Convert Trino ARRAY elements into Ruby Arrays
      if starts_with?(dtype, 'array(')
        return parse_array_element(data, dtype)

      # Convert Trino ROW elements into Ruby Hashes
      elsif starts_with?(dtype, 'row(')
        return parse_row_element(data, dtype)

      # If defined, use scalar_parser to convert scalar types
      elsif !scalar_parser.nil?
        return scalar_parser.call(data, prepare_type_for_scalar_parser(dtype))
      end

      # Otherwise, values are returned unaltered
      data
    end

    private

    # Private: Remove quotation marks and replace the spaces of the
    # 'with time zone' suffix, which is how scalar parsers receive types.
    #
    # Returns a string.
    def prepare_type_for_scalar_parser(type)
      type.gsub('"', '').gsub(' with time zone', '_with_time_zone')
    end

    def parse_array_element(data, dtype)
      # If the element is empty, return an empty array
      return [] if blank?(data)

      # Inner data type will be the current dtype with `array(` and `)` chopped off
      inner_dtype = inner_type(dtype)

      data.map { |inner_data| value(inner_data, inner_dtype) }
    end

    def parse_row_element(data, dtype)
      # If the element is empty, return an empty object
      return {} if blank?(data)

      parsed_row_element = {}

      split_row_fields(inner_type(dtype)).each_with_index do |field, i|
        # Fields without a name are left out since there is no key for them.
        next unless (match = field.match(ROW_FIELD_REGEX))

        parsed_row_element[unquote(match[1])] = value(data[i], match[2])
      end

      parsed_row_element
    end

    # Private: Get what is between the outermost parentheses of a type.
    def inner_type(dtype)
      dtype[(dtype.index('(') + 1)...dtype.rindex(')')]
    end

    # Private: Split the fields of a row at the commas that are not inside
    # parentheses or a quoted name.
    #
    # Returns an array of strings like 'name type', or 'type' if the field has no name.
    def split_row_fields(fields)
      depth = 0
      fields.scan(ROW_TOKEN_REGEX).each_with_object([+'']) { |token, result|
        depth += 1 if token == '('
        depth -= 1 if token == ')'

        if token == ',' && depth.zero?
          result << +''
        else
          result.last << token
        end
      }.map(&:strip)
    end

    def unquote(name)
      name.start_with?('"') ? name[1..-2].gsub('""', '"') : name
    end

    def blank?(obj)
      obj.respond_to?(:empty?) ? !!obj.empty? : !obj
    end

    def starts_with?(str, prefix)
      prefix.respond_to?(:to_str) && str[0, prefix.length] == prefix
    end
  end
end
