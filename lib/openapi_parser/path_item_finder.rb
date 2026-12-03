class OpenAPIParser::PathItemFinder
  # @param [OpenAPIParser::Schemas::Paths] paths
  def initialize(paths)
    @paths = paths
  end

  # find operation object and if not exist return nil
  # @param [String, Symbol] http_method like (get, post .... allow symbol)
  # @param [String] request_path
  # @return [Result, nil]
  def operation_object(http_method, request_path)
    if (path_item_object = @paths.path[request_path])
      if (op = path_item_object.operation(http_method))
        return Result.new(path_item_object, op, request_path, {}) # find no path_params path
      end
    end

    # check with path_params
    parse_request_path(http_method, request_path)
  end

  class Result
    attr_reader :path_item_object, :operation_object, :original_path, :path_params
    # @!attribute [r] path_item_object
    #   @return [OpenAPIParser::Schemas::PathItem]
    # @!attribute [r] operation_object
    #   @return [OpenAPIParser::Schemas::Operation]
    # @!attribute [r] path_params
    #   @return [Hash{String => String}]
    # @!attribute [r] original_path
    #   @return [String]

    def initialize(path_item_object, operation_object, original_path, path_params)
      @path_item_object = path_item_object
      @operation_object = operation_object
      @original_path = original_path
      @path_params = path_params
    end
  end

  # A path from the document, like "/users/{id}", split into segments once,
  # so that request paths are matched against it without splitting it or
  # compiling its regexps again.
  class PathTemplate
    # @!attribute [r] path
    #   @return [String]
    # @!attribute [r] depth
    #   @return [Integer] the number of segments
    attr_reader :path, :depth

    # @param [String] path
    def initialize(path)
      @path = path
      @segments = path.split('/').map { |text| Segment.new(text) }
      @depth = @segments.size
    end

    # @param [Array<String>] request_segments the request path split on "/", as many as depth
    # @return [Hash{String => String}, nil] the path parameters, or nil when the request path does not match
    # EXAMPLE: PathTemplate.new('/org/{org_id}').match(['', 'org', '1']) => { 'org_id' => '1' }
    def match(request_segments)
      return nil unless literal_segments_match?(request_segments)

      params = {}
      @segments.each_with_index do |segment, i|
        request_segment = request_segments[i]
        segment_params = segment.params(request_segment)
        if segment_params
          params.merge!(segment_params)
        elsif segment.text != request_segment
          return nil
        end
      end
      params
    end

    private

      # Compares the segments without parameters, which rules out most
      # templates without allocating.
      def literal_segments_match?(request_segments)
        @segments.each_with_index do |segment, i|
          return false unless segment.parameterized? || segment.text == request_segments[i]
        end
        true
      end
  end

  # One segment of a path template, like "users", "{id}" or "{id}.json".
  class Segment
    # @!attribute [r] text
    #   @return [String]
    attr_reader :text

    # @param [String] text
    def initialize(text)
      @text = text
      @regexp = build_regexp
    end

    # @return [Boolean] whether the segment has parameters
    def parameterized?
      !@regexp.nil?
    end

    # @param [String] request_segment
    # @return [Hash{String => String}, nil] the parameters in this segment, or
    #   nil when it has none or the request segment does not match
    def params(request_segment)
      return nil unless @regexp

      matches = @regexp.match(request_segment)
      return nil unless matches

      # Match up the captured names with the captured values as a hash
      matches.names.zip(matches.captures).to_h
    end

    private

      # @return [Regexp, nil] nil when the segment has no parameters
      def build_regexp
        parameters = path_parameters
        return nil if parameters.empty?

        # If there are regex special characters in the path, the regex will
        # be too permissive, so escape the non-parameter parts.
        components = []
        unprocessed = @text.dup
        parameters.each do |parameter|
          parts = unprocessed.partition(parameter)
          components << Regexp.escape(parts[0]) unless parts[0] == ''
          components << "(?<#{param_name(parameter)}>.+)"
          unprocessed = parts[2]
        end
        components << Regexp.escape(unprocessed) unless unprocessed == ''

        Regexp.new(components.join(''))
      end

      def path_parameters
        # OAS3 follows a RFC6570 subset for URL templates
        # https://swagger.io/docs/specification/serialization/#uri-templates
        # A URL template param can be preceded optionally by a "." or ";", and can be succeeded optionally by a "*";
        # this regex returns a match of the full parameter name with all of these modifiers. Ex: {;id*}
        parameters = @text.scan(/(\{[\.;]*[^\{\*\}]+\**\})/)
        # The `String#scan` method returns an array of arrays; we want an array of strings
        parameters.collect { |param| param[0] }
      end

      # get the parameter name from the schema path item
      # EXAMPLE: param_name('{id}') => 'id'
      def param_name(schema_path_item)
        schema_path_item[1..(schema_path_item.length - 2)]
      end
  end

  def parse_path_parameters(schema_path, request_path)
    Segment.new(schema_path).params(request_path)
  end

  private

    # check if there is a identical path in the schema (without any param)
    def matches_directly?(request_path, http_method)
      @paths.path[request_path]&.operation(http_method)
    end

    # check if the path item is a template
    # EXAMPLE: path_template?('{id}') => true
    def path_template?(schema_path_item)
      schema_path_item.start_with?('{') && schema_path_item.end_with?('}')
    end

    # The document's paths grouped by depth, so that a request is only
    # compared with paths that have as many segments. Built on first use.
    # @return [Hash{Integer => Array<PathTemplate>}]
    def templates_by_depth
      @templates_by_depth ||= @paths.path.keys.map { |path| PathTemplate.new(path) }.group_by(&:depth)
    end

    # find all matching paths with parameters extracted
    # EXAMPLE:
    # [
    #    ['/user/{id}/edit', { 'id' => 1 }],
    #    ['/user/{id}/{action}', { 'id' => 1, 'action' => 'edit' }],
    #  ]
    def matching_paths_with_params(request_path, http_method)
      splitted_request_path = request_path.split('/')

      (templates_by_depth[splitted_request_path.size] || []).reduce([]) do |result, template|
        next result unless @paths.path[template.path].operation(http_method)

        extracted_params = template.match(splitted_request_path)
        result << [template.path, extracted_params] if extracted_params
        result
      end
    end

    # find matching path and extract params
    # EXAMPLE: find_path_and_params('get', '/user/1') => ['/user/{id}', { 'id' => 1 }]
    def find_path_and_params(http_method, request_path)
      return [request_path, {}] if matches_directly?(request_path, http_method)

      matching = matching_paths_with_params(request_path, http_method)

      # if there are many matching paths, return the one with the smallest number of params
      # (prefer /user/{id}/action over /user/{param_1}/{param_2} )
      matching.min_by { |match| match[1].size }
    end

    def parse_request_path(http_method, request_path)
      original_path, path_params = find_path_and_params(http_method, request_path)
      return nil unless original_path # # can't find

      path_item_object = @paths.path[original_path]
      obj = path_item_object.operation(http_method.to_s)
      return nil unless obj

      Result.new(path_item_object, obj, original_path, path_params)
    end
end
