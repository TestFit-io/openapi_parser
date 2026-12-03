require_relative '../spec_helper'

RSpec.describe OpenAPIParser::PathItemFinder do
  let(:root) { OpenAPIParser.parse(petstore_schema, {}) }

  describe 'parse_path_parameters' do
    subject { OpenAPIParser::PathItemFinder.new(root.paths) }

    it 'matches a single parameter with no additional characters' do
      result = subject.parse_path_parameters('{id}', '123')
      expect(result).to eq({'id' => '123'})
    end

    it 'matches a single parameter with extension' do
      result = subject.parse_path_parameters('{id}.json', '123.json')
      expect(result).to eq({'id' => '123'})
    end

    it 'matches a single parameter with additional characters' do
      result = subject.parse_path_parameters('stuff_{id}_hoge', 'stuff_123_hoge')
      expect(result).to eq({'id' => '123'})
    end

    it 'matches multiple parameters with additional characters' do
      result = subject.parse_path_parameters('{stuff_with_underscores-and-hyphens}_{id}_hoge', '4_123_hoge')
      expect(result).to eq({'stuff_with_underscores-and-hyphens' => '4', 'id' => '123'})
    end

    # Open API spec does not specifically define what characters are acceptable as a parameter name,
    # so allow everything in between {}.
    it 'matches when parameter contains regex characters' do
      result = subject.parse_path_parameters('{id?}.json', '123.json')
      expect(result).to eq({'id?' => '123'})

      result = subject.parse_path_parameters('{id.}.json', '123.json')
      expect(result).to eq({'id.' => '123'})

      result = subject.parse_path_parameters('{{id}}.json', '{123}.json')
      expect(result).to eq({'id' => '123'})
    end

    it 'fails to match' do
      result = subject.parse_path_parameters('stuff_{id}_', '123')
      expect(result).to be_nil

      result = subject.parse_path_parameters('{p1}-{p2}.json', 'foo.json')
      expect(result).to be_nil

      result = subject.parse_path_parameters('{p1}.json', 'foo.txt')
      expect(result).to be_nil

      result = subject.parse_path_parameters('{{id}}.json', '123.json')
      expect(result).to be_nil
    end

    it 'fails to match when a Regex escape character is used in the path' do
      result = subject.parse_path_parameters('{id}.json', '123-json')
      expect(result).to be_nil
    end

    it 'fails to match no input' do
      result = subject.parse_path_parameters('', '')
      expect(result).to be_nil
    end

    it 'matches when the last character of the variable is the same as the next character' do
      result = subject.parse_path_parameters('{p1}schedule', 'adminsschedule')
      expect(result).to eq({'p1' => 'admins'})

      result = subject.parse_path_parameters('{p1}schedule', 'usersschedule')
      expect(result).to eq({'p1' => 'users'})
    end
  end

  describe 'find' do
    subject { OpenAPIParser::PathItemFinder.new(root.paths) }

    it do
      expect(subject.class).to eq OpenAPIParser::PathItemFinder

      result = subject.operation_object(:get, '/pets')
      expect(result.class).to eq OpenAPIParser::PathItemFinder::Result
      expect(result.original_path).to eq('/pets')
      expect(result.operation_object.object_reference).to eq root.find_object('#/paths/~1pets/get').object_reference
      expect(result.path_params.empty?).to eq true

      result = subject.operation_object(:get, '/pets/1')
      expect(result.original_path).to eq('/pets/{id}')
      expect(result.operation_object.object_reference).to eq root.find_object('#/paths/~1pets~1{id}/get').object_reference
      expect(result.path_params['id']).to eq '1'

      result = subject.operation_object(:post, '/pets/lessie/adopt/123')
      expect(result.original_path).to eq('/pets/{nickname}/adopt/{param_2}')
      expect(result.operation_object.object_reference)
        .to eq root.find_object('#/paths/~1pets~1{nickname}~1adopt~1{param_2}/post').object_reference
      expect(result.path_params['nickname']).to eq 'lessie'
      expect(result.path_params['param_2']).to eq '123'
    end

    it 'matches path items that end in a file extension' do
      result = subject.operation_object(:get, '/animals/123/456.json')
      expect(result.original_path).to eq('/animals/{groupId}/{id}.json')
      expect(result.operation_object.object_reference).to eq root.find_object('#/paths/~1animals~1{groupId}~1{id}.json/get').object_reference
      expect(result.path_params['groupId']).to eq '123'
      expect(result.path_params['id']).to eq '456'
    end

    it 'ignores invalid HTTP methods' do
      expect(subject.operation_object(:exit, '/pets')).to eq(nil)
      expect(subject.operation_object(:blah, '/pets')).to eq(nil)
    end
  end

  describe OpenAPIParser::PathItemFinder::PathTemplate do
    subject { described_class.new('/org/{org_id}/users/{id}.json') }

    it 'counts its segments' do
      expect(subject.path).to eq '/org/{org_id}/users/{id}.json'
      expect(subject.depth).to eq 5
    end

    it 'returns the path parameters of a matching request path' do
      expect(subject.match(['', 'org', '1', 'users', '2.json'])).to eq({ 'org_id' => '1', 'id' => '2' })
    end

    it 'returns an empty Hash for a matching path without parameters' do
      expect(described_class.new('/pets').match(['', 'pets'])).to eq({})
    end

    it 'does not match when a segment without parameters differs' do
      expect(subject.match(['', 'orgs', '1', 'users', '2.json'])).to be_nil
    end

    it 'does not match when a segment with parameters does not match' do
      expect(subject.match(['', 'org', '1', 'users', '2.xml'])).to be_nil
    end
  end

  describe OpenAPIParser::PathItemFinder::Segment do
    it 'has no parameters for a literal segment' do
      segment = described_class.new('users')
      expect(segment.parameterized?).to eq false
      expect(segment.params('users')).to be_nil
    end

    it 'returns the parameters of a matching segment' do
      segment = described_class.new('{id}.json')
      expect(segment.parameterized?).to eq true
      expect(segment.params('123.json')).to eq({ 'id' => '123' })
    end

    it 'returns nil when the request segment does not match' do
      expect(described_class.new('{id}.json').params('123.xml')).to be_nil
    end
  end
end
