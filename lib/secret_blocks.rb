# frozen_string_literal: true

module SecretBlocks
  OPEN_TAG_REGEX = /<secret\s*>/i.freeze
  CLOSE_TAG_REGEX = %r{</secret\s*>}i.freeze
  BLOCK_REGEX = %r{<secret\s*>(.*?)</secret\s*>}im.freeze

  RSS_PLACEHOLDER_HTML = '<p>（この部分はパスワード保護されています）</p>'

  module_function

  def present?(html)
    text = html.to_s
    text.match?(OPEN_TAG_REGEX) || text.match?(CLOSE_TAG_REGEX)
  end

  def normalize(html)
    normalized = html.to_s.dup
    normalize_open_tags!(normalized)
    normalize_close_tags!(normalized)
    normalized
  end

  def extract(html)
    return { html: html.to_s, blocks: [] } unless present?(html)

    normalized = normalize(html)
    blocks = []
    transformed = normalized.gsub(BLOCK_REGEX) do
      id = "secret-block-#{blocks.length}"
      content = ::Regexp.last_match(1).strip
      blocks << { id: id, plaintext: content }
      placeholder_html(id)
    end

    validate_no_stray_tags!(transformed)
    { html: transformed, blocks: blocks }
  end

  def unwrap(html)
    return html.to_s unless present?(html)

    normalized = normalize(html)
    unwrapped = normalized.gsub(BLOCK_REGEX) { ::Regexp.last_match(1).strip }
    validate_no_stray_tags!(unwrapped)
    unwrapped
  end

  def mask(html)
    return html.to_s unless present?(html)

    normalized = normalize(html)
    masked = normalized.gsub(BLOCK_REGEX, RSS_PLACEHOLDER_HTML)
    validate_no_stray_tags!(masked)
    masked
  end

  def placeholder_html(id)
    <<~HTML.strip
      <details class="secret-block" data-secret-block-id="#{id}" data-pagefind-ignore>
        <summary class="secret-block__summary">
          <span class="secret-block__title">非公開コンテンツ（要パスワード）</span>
          <span class="secret-block__hint">クリックして解除</span>
        </summary>
        <div class="secret-block__content"></div>
        <noscript>
          <p class="secret-block__noscript">この内容を表示するには JavaScript が必要です。</p>
        </noscript>
      </details>
    HTML
  end

  def normalize_open_tags!(html)
    html.gsub!(%r{<p>\s*<secret\s*>\s*</p>}i, '<secret>')
    html.gsub!(/<p>\s*<secret\s*>\s*/i, '<secret><p>')
    html.gsub!(%r{\s*<secret\s*>\s*</p>}i, "</p>\n<secret>")
  end

  def normalize_close_tags!(html)
    html.gsub!(%r{<p>\s*</secret\s*>\s*</p>}i, '</secret>')
    html.gsub!(%r{\s*</secret\s*>\s*</p>}i, '</p></secret>')
    html.gsub!(%r{<p>\s*</secret\s*>\s*}i, "</secret>\n<p>")
  end

  def validate_no_stray_tags!(html)
    return unless present?(html)

    raise 'Unmatched <secret> or </secret> tag found in page content'
  end

  private_class_method :normalize_open_tags!, :normalize_close_tags!, :validate_no_stray_tags!
end
