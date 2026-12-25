require 'spec_helper'
require_relative '../../lib/secret_blocks'

RSpec.describe SecretBlocks do
  describe '.extract' do
    it 'returns untouched html and no blocks when no secret tags exist' do
      html = '<p>public paragraph</p>'
      result = described_class.extract(html)

      expect(result[:html]).to eq(html)
      expect(result[:blocks]).to eq([])
    end

    it 'extracts a secret block surrounded by blank lines in markdown output' do
      html = <<~HTML
        <p>before</p>

        <p><secret></p>

        <p>hidden <strong>text</strong></p>

        <p></secret></p>

        <p>after</p>
      HTML

      result = described_class.extract(html)

      expect(result[:blocks]).to eq(
        [
          { id: 'secret-block-0', plaintext: '<p>hidden <strong>text</strong></p>' }
        ]
      )
      expect(result[:html]).not_to include('hidden')
      expect(result[:html]).to include('data-secret-block-id="secret-block-0"')
      expect(result[:html]).to include('data-pagefind-ignore')
      expect(result[:html]).to include('<p>before</p>')
      expect(result[:html]).to include('<p>after</p>')
    end

    it 'preserves paragraph tags when secret tags have no inner blank lines' do
      html = "<p><secret>\nonly secret\n</secret></p>"
      result = described_class.extract(html)

      expect(result[:blocks]).to eq(
        [
          { id: 'secret-block-0', plaintext: '<p>only secret</p>' }
        ]
      )
      expect(result[:html]).to start_with('<details class="secret-block"')
      expect(result[:html]).to end_with('</details>')
    end

    it 'normalizes closing secret tag attached to the final paragraph' do
      html = "<p><secret></p>\n\n<h3>Title</h3>\n\n<p><img src=\"a.jpg\">\n</secret></p>"
      result = described_class.extract(html)

      expect(result[:blocks]).to eq(
        [
          { id: 'secret-block-0', plaintext: "<h3>Title</h3>\n\n<p><img src=\"a.jpg\"></p>" }
        ]
      )
    end

    it 'normalizes opening secret tag attached to the first paragraph' do
      html = "<p><secret>\nfirst</p>\n\n<p>second</p>\n\n<p></secret></p>"
      result = described_class.extract(html)

      expect(result[:blocks]).to eq(
        [
          { id: 'secret-block-0', plaintext: "<p>first</p>\n\n<p>second</p>" }
        ]
      )
    end

    it 'extracts multiple secret blocks with sequential ids' do
      html = '<p><secret></p><p>one</p><p></secret></p><p>mid</p><p><secret></p><p>two</p><p></secret></p>'
      result = described_class.extract(html)

      expect(result[:blocks]).to eq(
        [
          { id: 'secret-block-0', plaintext: '<p>one</p>' },
          { id: 'secret-block-1', plaintext: '<p>two</p>' }
        ]
      )
      expect(result[:html]).to include('data-secret-block-id="secret-block-0"')
      expect(result[:html]).to include('data-secret-block-id="secret-block-1"')
      expect(result[:html]).to include('<p>mid</p>')
    end

    it 'ignores escaped secret tags inside code blocks' do
      html = '<pre><code>&lt;secret&gt;example&lt;/secret&gt;</code></pre>'
      result = described_class.extract(html)

      expect(result[:html]).to eq(html)
      expect(result[:blocks]).to eq([])
    end

    it 'raises an error when a secret tag is unclosed' do
      html = "<p><secret></p>\n<p>leaked</p>"

      expect { described_class.extract(html) }.to raise_error(RuntimeError, /Unmatched <secret>/)
    end

    it 'raises an error when a closing secret tag has no opening tag' do
      html = "<p>public</p>\n<p></secret></p>"

      expect { described_class.extract(html) }.to raise_error(RuntimeError, /Unmatched <secret>/)
    end
  end

  describe '.unwrap' do
    it 'removes secret wrapper tags while keeping inner html intact' do
      html = "<p>before</p>\n<p><secret>\nsecret body\n</secret></p>\n<p>after</p>"

      expect(described_class.unwrap(html)).to eq("<p>before</p>\n<p>secret body</p>\n<p>after</p>")
    end
  end

  describe '.mask' do
    it 'replaces secret blocks with a static placeholder for RSS feeds' do
      html = "<p>before</p>\n<p><secret></p>\n<p>private info</p>\n<p></secret></p>\n<p>after</p>"
      masked = described_class.mask(html)

      expect(masked).not_to include('private info')
      expect(masked).to include(described_class::RSS_PLACEHOLDER_HTML)
      expect(masked).to include('<p>before</p>')
      expect(masked).to include('<p>after</p>')
    end
  end
end
