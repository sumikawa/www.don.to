require 'fileutils'
require 'json'
require 'rack'
require 'tmpdir'
require 'spec_helper'
require_relative '../../lib/api_server'

RSpec.describe ApiServer do
  let(:tabelog_html) do
    <<~HTML
      <pre class="address">
      <a href="https://s.tabelog.com/kanagawa/A1406/A140601/14046085/">くりはま家</a>
      神奈川県横須賀市久里浜4-15-2 1F
      046-835-3113
      </pre>
    HTML
  end

  def post_content(root, path, content)
    app = described_class.new(nil, root: root)
    env = Rack::MockRequest.env_for(
      'http://localhost/',
      method: 'POST',
      input: { path: path, content: content }.to_json,
      'CONTENT_TYPE' => 'application/json',
      'HTTP_HOST' => 'localhost'
    )
    app.call(env)
  end

  describe 'POST /' do
    it 'expands desktop tabelog.com URLs' do
      url = 'https://tabelog.com/kanagawa/A1406/A140601/14046085/'
      Dir.mktmpdir do |tmpdir|
        FileUtils.mkdir_p(File.join(tmpdir, 'source', 'diary'))
        allow_any_instance_of(described_class).to receive(:tabelog).with(url).and_return(tabelog_html)

        status, = post_content(tmpdir, '/diary/test.html.md.erb', "#{url}\n")

        expect(status).to eq(200)
        expect(File.read(File.join(tmpdir, 'source', 'diary', 'test.html.md.erb'))).to eq(tabelog_html)
      end
    end

    it 'expands mobile s.tabelog.com URLs' do
      url = 'https://s.tabelog.com/kanagawa/A1406/A140601/14046085/'
      Dir.mktmpdir do |tmpdir|
        FileUtils.mkdir_p(File.join(tmpdir, 'source', 'diary'))
        allow_any_instance_of(described_class).to receive(:tabelog).with(url).and_return(tabelog_html)

        status, = post_content(tmpdir, '/diary/test.html.md.erb', "本文\n\n#{url}\n")

        expect(status).to eq(200)
        expect(File.read(File.join(tmpdir, 'source', 'diary', 'test.html.md.erb'))).to eq("本文\n\n#{tabelog_html}")
      end
    end

    it 'keeps the original line when tabelog raises an error' do
      url = 'https://s.tabelog.com/kanagawa/A1406/A140601/14046085/'
      Dir.mktmpdir do |tmpdir|
        FileUtils.mkdir_p(File.join(tmpdir, 'source', 'diary'))
        allow_any_instance_of(described_class).to receive(:tabelog).with(url).and_raise(StandardError, 'network error')

        status, = post_content(tmpdir, '/diary/test.html.md.erb', "#{url}\n")

        expect(status).to eq(200)
        expect(File.read(File.join(tmpdir, 'source', 'diary', 'test.html.md.erb'))).to eq("#{url}\n")
      end
    end
  end
end
