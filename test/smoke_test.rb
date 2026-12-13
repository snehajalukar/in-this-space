require_relative '../app'
require 'tmpdir'
require 'net/http'

Dir.mktmpdir do |dir|
  app = SpaceApp.new(password: 'test-only-password', path: File.join(dir, 'test.pstore'))
  server = WEBrick::HTTPServer.new(Port: 0, BindAddress: '127.0.0.1', AccessLog: [], Logger: WEBrick::Log.new(File::NULL))
  server.mount_proc('/') { |req, res| app.call(req, res) }
  thread = Thread.new { server.start }
  port = server.config[:Port]
  def request(port, method, path, body = nil, headers = {})
    req = method == :post ? Net::HTTP::Post.new(path) : Net::HTTP::Get.new(path)
    headers.each { |key, value| req[key] = value }
    if body
      req['Content-Type'] = 'application/json'
      req.body = JSON.generate(body)
    end
    Net::HTTP.start('127.0.0.1', port, nil) { |http| http.request(req) }
  end
  def assert(condition, description)
    raise "FAILED: #{description}" unless condition
    puts "PASS: #{description}"
  end
  begin
    assert(JSON.parse(request(port, :get, '/api/words').body)['prompt'] == SpaceApp::DEFAULT_PROMPT, 'default prompt')
    assert(request(port, :post, '/api/admin/prompt', { prompt: 'unauthorized' }).code == '401', 'anonymous prompt change denied')
    assert(request(port, :get, '/health').code == '200', 'health check')
    assert(request(port, :post, '/api/admin/reset', {}).code == '401', 'anonymous reset denied')
    assert(request(port, :post, '/api/admin/login', { password: 'wrong' }).code == '401', 'wrong password denied')
    assert(request(port, :post, '/api/words', { word: 'Hopeful' }).code == '200', 'first word')
    second = request(port, :post, '/api/words', { word: 'hopeful' })
    assert(JSON.parse(second.body)['words'] == [{ 'word' => 'hopeful', 'count' => 2 }], 'case-insensitive duplicate count')
    assert(request(port, :post, '/api/words', { word: '<script>' }).code == '422', 'invalid input rejected')
    login = request(port, :post, '/api/admin/login', { password: 'test-only-password' })
    assert(login.code == '200', 'correct password accepted')
    cookie = login['Set-Cookie'].split(';').first
    headers = { 'Cookie' => cookie }
    assert(request(port, :post, '/api/admin/reset', {}, headers).code == '403', 'missing CSRF denied')
    assert(request(port, :post, '/api/admin/prompt', { prompt: 'unauthorized' }, headers).code == '403', 'prompt requires CSRF')
    headers['X-CSRF-Token'] = JSON.parse(login.body)['csrf']
    assert(request(port, :post, '/api/admin/prompt', { prompt: '   ' }, headers).code == '422', 'blank prompt denied')
    assert(request(port, :post, '/api/admin/prompt', { prompt: 'x' * 251 }, headers).code == '422', 'long prompt denied')
    updated = JSON.parse(request(port, :post, '/api/admin/prompt', { prompt: 'What gives you joy?' }, headers).body)
    assert(updated['prompt'] == 'What gives you joy?' && updated['total'] == 2, 'prompt saved without clearing words')
    assert(JSON.parse(request(port, :get, '/api/words').body)['prompt'] == 'What gives you joy?', 'public prompt updated')
    reopened = SpaceApp.new(password: 'test-only-password', path: File.join(dir, 'test.pstore'))
    assert(reopened.send(:snapshot)[:prompt] == 'What gives you joy?', 'prompt persisted across app initialization')
    assert(request(port, :post, '/api/admin/reset', {}, headers).code == '200', 'admin reset accepted')
    assert(JSON.parse(request(port, :get, '/api/words').body)['total'] == 0, 'shared cloud empty')
    assert(JSON.parse(request(port, :get, '/api/words').body)['prompt'] == 'What gives you joy?', 'cloud reset preserves prompt')
    assert(JSON.parse(request(port, :post, '/api/admin/prompt', { prompt: SpaceApp::DEFAULT_PROMPT }, headers).body)['prompt'] == SpaceApp::DEFAULT_PROMPT, 'restore default prompt')
    assert(request(port, :post, '/api/admin/logout', {}, headers).code == '200', 'logout')
    assert(request(port, :get, '/api/admin/status', nil, headers).code == '401', 'logged-out session denied')
  ensure
    server.shutdown
    thread.join
  end
end
