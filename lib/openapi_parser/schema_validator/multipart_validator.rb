class OpenAPIParser::SchemaValidator
  # Validates a multipart/form-data body, where `format: binary` is a file part
  # rather than any value.
  class MultipartValidator < OpenAPIParser::SchemaValidator
    private

    def string_validator
      @string_validator ||= FilePartValidator.new(self, @allow_empty_date_and_datetime, @coerce_value, @datetime_coerce_class, @date_coerce_class)
    end
  end

  class FilePartValidator < StringValidator
    def coerce_and_validate(value, schema, **keyword_args)
      return super unless schema.format == 'binary'
      return [value, nil] if file?(value) || value == ''

      [nil, OpenAPIParser::NotFile.new(value, schema.object_reference)]
    end

    private

    # Rack parses a file part into a Hash holding its Tempfile.
    def file?(value)
      value.respond_to?(:read) || (value.is_a?(Hash) && (value.key?(:tempfile) || value.key?('tempfile')))
    end
  end
end
