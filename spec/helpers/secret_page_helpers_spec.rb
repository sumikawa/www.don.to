require 'spec_helper'
require_relative '../../helpers/secret_page_helpers'

RSpec.describe SecretPageHelpers do
  let(:helper) { Class.new { include SecretPageHelpers }.new }

  around do |example|
    previous = ENV.fetch('SECRET_PAGE_PASSWORD', nil)
    ENV['SECRET_PAGE_PASSWORD'] = 'test-password'
    example.run
    ENV['SECRET_PAGE_PASSWORD'] = previous
  end

  describe '#encrypted_secret_page_payload' do
    it 'encrypts a payload that can be decrypted with the same password' do
      payload = helper.encrypted_secret_page_payload('<p>secret body</p>')

      expect(payload).to include(
        v: 1,
        kdf: 'PBKDF2-HMAC-SHA256',
        cipher: 'AES-256-GCM',
        iterations: 210_000
      )

      decrypted = helper.decrypt_secret_page_payload(payload.transform_keys(&:to_s), 'test-password')
      expect(decrypted).to eq('<p>secret body</p>')
    end

    it 'produces different ciphertexts for the same plaintext' do
      first = helper.encrypted_secret_page_payload('<p>secret body</p>')
      second = helper.encrypted_secret_page_payload('<p>secret body</p>')

      expect(first[:ciphertext]).not_to eq(second[:ciphertext])
    end
  end

  describe '#secret_page_password!' do
    it 'raises when the build password is missing' do
      ENV.delete('SECRET_PAGE_PASSWORD')
      expect { helper.secret_page_password! }.to raise_error(RuntimeError, /SECRET_PAGE_PASSWORD/)
    end
  end

  describe '#encrypted_secret_blocks_payload' do
    it 'encrypts multiple blocks with a shared salt and distinct IVs' do
      blocks = [
        { id: 'secret-block-0', plaintext: '<p>first secret</p>' },
        { id: 'secret-block-1', plaintext: '<p>second secret</p>' }
      ]

      payload = helper.encrypted_secret_blocks_payload(blocks)

      expect(payload).to include(
        v: 1,
        kdf: 'PBKDF2-HMAC-SHA256',
        cipher: 'AES-256-GCM',
        iterations: 210_000
      )
      expect(payload[:blocks].length).to eq(2)
      expect(payload[:blocks][0][:iv]).not_to eq(payload[:blocks][1][:iv])

      parsed = JSON.parse(JSON.generate(payload))
      decrypted = helper.decrypt_secret_blocks_payload(parsed, 'test-password')
      expect(decrypted).to eq(
        'secret-block-0' => '<p>first secret</p>',
        'secret-block-1' => '<p>second secret</p>'
      )
    end
  end

  describe '#process_secret_blocks' do
    it 'does not require SECRET_PAGE_PASSWORD when no secret tags exist' do
      ENV.delete('SECRET_PAGE_PASSWORD')
      result = helper.process_secret_blocks('<p>public only</p>')

      expect(result).to eq(html: '<p>public only</p>', payload_json: nil)
    end

    it 'replaces secret blocks with collapsed placeholders and decryptable JSON payload' do
      html = "<p>public</p>\n<p><secret></p>\n<p>top secret</p>\n<p></secret></p>"
      result = helper.process_secret_blocks(html)

      expect(result[:html]).to include('<p>public</p>')
      expect(result[:html]).to include('data-secret-block-id="secret-block-0"')
      expect(result[:html]).not_to include('top secret')

      parsed = JSON.parse(result[:payload_json])
      decrypted = helper.decrypt_secret_blocks_payload(parsed, 'test-password')
      expect(decrypted).to eq('secret-block-0' => '<p>top secret</p>')
    end
  end

  describe '#unwrap_secret_blocks' do
    it 'removes secret wrapper tags cleanly' do
      html = "<p><secret>\nhidden\n</secret></p>"
      expect(helper.unwrap_secret_blocks(html)).to eq('<p>hidden</p>')
    end
  end

  describe '#mask_secret_blocks' do
    it 'masks secret block content' do
      html = "<p>visible</p>\n<p><secret></p>\n<p>hidden</p>\n<p></secret></p>"
      masked = helper.mask_secret_blocks(html)

      expect(masked).to include('<p>visible</p>')
      expect(masked).not_to include('hidden')
      expect(masked).to include('パスワード保護されています')
    end
  end
end
