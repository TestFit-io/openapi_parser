require_relative '../../spec_helper'

RSpec.describe OpenAPIParser::SchemaValidator::MultipartValidator do
  let(:upload) { { 'type' => 'string', 'format' => 'binary' } }
  let(:root) do
    raw = {
      'openapi' => '3.0.0',
      'info' => { 'title' => 'test', 'version' => '1.0' },
      'paths' => {
        '/uploads' => {
          'post' => {
            'requestBody' => {
              'content' => {
                'multipart/form-data' => {
                  'schema' => {
                    'type' => 'object',
                    'properties' => {
                      'file' => upload,
                      'asset' => { 'type' => 'object', 'properties' => { 'content' => { 'allOf' => [upload] } } },
                      'fonts' => { 'type' => 'array', 'items' => upload },
                    },
                  },
                },
                'application/octet-stream' => { 'schema' => upload },
              },
            },
            'responses' => {
              '200' => { 'description' => 'the file', 'content' => { 'application/octet-stream' => { 'schema' => upload } } },
            },
          },
        },
      },
    }
    OpenAPIParser.parse(raw, strict_reference_validation: true)
  end
  let(:operation) { root.request_operation(:post, '/uploads') }
  let(:file_part) { { filename: 'plan.rsd', type: 'application/octet-stream', tempfile: Tempfile.new } }

  def validate(params, content_type = 'multipart/form-data')
    operation.validate_request_body(content_type, params)
  end

  context 'with a multipart/form-data request body' do
    it 'rejects text sent as a file part' do
      expect { validate({ 'file' => 'not-a-file' }) }.to raise_error(
        OpenAPIParser::NotFile,
        '#/paths/~1uploads/post/requestBody/content/multipart~1form-data/schema/properties/file ' \
        'expected a file, but received String: "not-a-file"'
      )
    end

    it 'rejects text in a nested file part wrapped in allOf' do
      expect { validate({ 'asset' => { 'content' => 'not-a-file' } }) }.to raise_error(OpenAPIParser::NotFile)
    end

    it 'rejects text among an array of file parts' do
      expect { validate({ 'fonts' => [file_part, 'not-a-file'] }) }.to raise_error(OpenAPIParser::NotFile)
    end

    it 'accepts a file part as parsed by Rack' do
      expect { validate({ 'file' => file_part, 'fonts' => [file_part] }) }.not_to raise_error
    end

    it 'accepts a file part with string keys' do
      expect { validate({ 'file' => { 'tempfile' => Tempfile.new } }) }.not_to raise_error
    end

    it 'accepts an IO-like upload' do
      expect { validate({ 'file' => Tempfile.new }) }.not_to raise_error
    end

    it 'accepts an empty part' do
      expect { validate({ 'file' => '' }) }.not_to raise_error
    end
  end

  context 'with a request body that is not multipart' do
    it 'accepts text for a binary body' do
      expect { validate('raw bytes', 'application/octet-stream') }.not_to raise_error
    end
  end

  context 'with a response body' do
    it 'accepts text for a binary body' do
      response = OpenAPIParser::RequestOperation::ValidatableResponseBody.new(200, 'raw bytes', { 'Content-Type' => 'application/octet-stream' })

      expect { operation.validate_response_body(response) }.not_to raise_error
    end
  end
end
