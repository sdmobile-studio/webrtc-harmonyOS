/*
 * Improved threaded WebRTC signaling server.
 * Keeps the original HTTP polling protocol used by the browser and Harmony app.
 */

#include <algorithm>
#include <atomic>
#include <csignal>
#include <cstdlib>
#include <cstring>
#include <fstream>
#include <iomanip>
#include <iostream>
#include <map>
#include <mutex>
#include <sstream>
#include <string>
#include <thread>
#include <vector>

#ifdef _WIN32
    #include <winsock2.h>
    #include <ws2tcpip.h>
    typedef int socklen_t;
    #define close closesocket
#else
    #include <arpa/inet.h>
    #include <errno.h>
    #include <netinet/in.h>
    #include <sys/socket.h>
    #include <unistd.h>
    #define INVALID_SOCKET -1
    #define SOCKET_ERROR -1
    typedef int SOCKET;
#endif

namespace {

constexpr int kDefaultPort = 8888;
constexpr int kSocketTimeoutSeconds = 15;
constexpr std::size_t kReadChunkSize = 8192;
constexpr std::size_t kMaxRequestSize = 512 * 1024;

struct Peer {
    int id = 0;
    std::string name;
};

struct Message {
    int fromPeerId = -1;
    std::string content;
};

struct HttpRequest {
    std::string method;
    std::string path;
    std::map<std::string, std::string> headers;
    std::string body;
};

std::mutex g_stateMutex;
std::map<int, Peer> g_peers;
std::map<int, std::vector<Message>> g_peerMessages;
std::atomic<int> g_nextPeerId{1};
std::atomic<bool> g_running{true};

std::string trim(const std::string& value) {
    const auto first = value.find_first_not_of(" \t\r\n");
    if (first == std::string::npos) {
        return "";
    }
    const auto last = value.find_last_not_of(" \t\r\n");
    return value.substr(first, last - first + 1);
}

std::string toLower(std::string value) {
    std::transform(value.begin(), value.end(), value.begin(), [](unsigned char c) {
        return static_cast<char>(std::tolower(c));
    });
    return value;
}

int hexValue(char c) {
    if (c >= '0' && c <= '9') {
        return c - '0';
    }
    if (c >= 'a' && c <= 'f') {
        return c - 'a' + 10;
    }
    if (c >= 'A' && c <= 'F') {
        return c - 'A' + 10;
    }
    return -1;
}

std::string urlDecode(const std::string& value) {
    std::string decoded;
    decoded.reserve(value.size());

    for (std::size_t i = 0; i < value.size(); ++i) {
        if (value[i] == '%' && i + 2 < value.size()) {
            const int hi = hexValue(value[i + 1]);
            const int lo = hexValue(value[i + 2]);
            if (hi >= 0 && lo >= 0) {
                decoded.push_back(static_cast<char>((hi << 4) | lo));
                i += 2;
                continue;
            }
        }

        if (value[i] == '+') {
            decoded.push_back(' ');
        } else {
            decoded.push_back(value[i]);
        }
    }

    return decoded;
}

std::string getQueryValue(const std::string& path, const std::string& key) {
    const auto queryPos = path.find('?');
    if (queryPos == std::string::npos || queryPos + 1 >= path.size()) {
        return "";
    }

    std::stringstream query(path.substr(queryPos + 1));
    std::string token;
    while (std::getline(query, token, '&')) {
        const auto eqPos = token.find('=');
        const std::string currentKey = token.substr(0, eqPos);
        if (currentKey != key) {
            continue;
        }

        const std::string rawValue = eqPos == std::string::npos ? "" : token.substr(eqPos + 1);
        return urlDecode(rawValue);
    }

    return "";
}

std::string getLegacyQueryPayload(const std::string& path) {
    const auto queryPos = path.find('?');
    if (queryPos == std::string::npos || queryPos + 1 >= path.size()) {
        return "";
    }
    return urlDecode(path.substr(queryPos + 1));
}

bool sendAll(SOCKET socket, const std::string& data) {
    std::size_t totalSent = 0;
    while (totalSent < data.size()) {
        const int sent = send(socket, data.data() + totalSent, static_cast<int>(data.size() - totalSent), 0);
        if (sent <= 0) {
            return false;
        }
        totalSent += static_cast<std::size_t>(sent);
    }
    return true;
}

std::string buildPeerListLocked() {
    std::ostringstream list;
    for (const auto& entry : g_peers) {
        list << entry.second.name << "," << entry.second.id << ",1\n";
    }
    return list.str();
}

std::string createHttpResponse(
    int statusCode,
    const std::string& statusText,
    const std::string& body,
    int pragmaPeerId = -1,
    const std::string& contentType = "text/plain; charset=utf-8") {
    std::ostringstream response;
    response << "HTTP/1.1 " << statusCode << ' ' << statusText << "\r\n";
    response << "Access-Control-Allow-Origin: *\r\n";
    response << "Access-Control-Allow-Methods: GET, POST, OPTIONS\r\n";
    response << "Access-Control-Allow-Headers: Content-Type\r\n";
    response << "Access-Control-Max-Age: 86400\r\n";
    if (pragmaPeerId > 0) {
        response << "Pragma: " << pragmaPeerId << "\r\n";
    }
    response << "Content-Type: " << contentType << "\r\n";
    response << "Content-Length: " << body.size() << "\r\n";
    response << "Connection: close\r\n";
    response << "\r\n";
    response << body;
    return response.str();
}

std::string createErrorResponse(int statusCode, const std::string& statusText, const std::string& message) {
    return createHttpResponse(statusCode, statusText, message + "\n");
}

bool configureClientSocket(SOCKET clientSocket) {
#ifdef _WIN32
    DWORD timeoutMs = kSocketTimeoutSeconds * 1000;
    return setsockopt(clientSocket, SOL_SOCKET, SO_RCVTIMEO, reinterpret_cast<const char*>(&timeoutMs),
                      sizeof(timeoutMs)) == 0;
#else
    struct timeval timeout {};
    timeout.tv_sec = kSocketTimeoutSeconds;
    timeout.tv_usec = 0;
    return setsockopt(clientSocket, SOL_SOCKET, SO_RCVTIMEO, &timeout, sizeof(timeout)) == 0;
#endif
}

bool readHttpRequest(SOCKET clientSocket, HttpRequest& request, std::string& errorMessage) {
    std::string raw;
    raw.reserve(kReadChunkSize);

    std::vector<char> buffer(kReadChunkSize);
    std::size_t expectedBodyLength = 0;
    bool headersParsed = false;

    while (raw.size() < kMaxRequestSize) {
        const int received = recv(clientSocket, buffer.data(), static_cast<int>(buffer.size()), 0);
        if (received <= 0) {
            errorMessage = raw.empty() ? "failed to receive request" : "request truncated";
            return false;
        }

        raw.append(buffer.data(), static_cast<std::size_t>(received));

        const auto headerEnd = raw.find("\r\n\r\n");
        if (!headersParsed && headerEnd != std::string::npos) {
            headersParsed = true;
            const std::string headerBlock = raw.substr(0, headerEnd);
            std::istringstream stream(headerBlock);
            std::string line;

            if (!std::getline(stream, line)) {
                errorMessage = "invalid request line";
                return false;
            }

            if (!line.empty() && line.back() == '\r') {
                line.pop_back();
            }

            std::istringstream requestLine(line);
            if (!(requestLine >> request.method >> request.path)) {
                errorMessage = "invalid request line";
                return false;
            }

            while (std::getline(stream, line)) {
                if (!line.empty() && line.back() == '\r') {
                    line.pop_back();
                }
                const auto colonPos = line.find(':');
                if (colonPos == std::string::npos) {
                    continue;
                }
                request.headers[toLower(trim(line.substr(0, colonPos)))] = trim(line.substr(colonPos + 1));
            }

            const auto headerIt = request.headers.find("content-length");
            if (headerIt != request.headers.end()) {
                try {
                    expectedBodyLength = static_cast<std::size_t>(std::stoul(headerIt->second));
                } catch (const std::exception&) {
                    errorMessage = "invalid Content-Length";
                    return false;
                }

                if (expectedBodyLength > kMaxRequestSize) {
                    errorMessage = "request body too large";
                    return false;
                }
            }
        }

        if (!headersParsed) {
            continue;
        }

        const auto parsedHeaderEnd = raw.find("\r\n\r\n");
        const std::size_t bodyOffset = parsedHeaderEnd + 4;
        if (raw.size() >= bodyOffset + expectedBodyLength) {
            request.body = raw.substr(bodyOffset, expectedBodyLength);
            return true;
        }
    }

    errorMessage = "request exceeded max size";
    return false;
}

bool parseIntStrict(const std::string& text, int& value) {
    try {
        std::size_t parsedLength = 0;
        value = std::stoi(text, &parsedLength);
        return parsedLength == text.size();
    } catch (const std::exception&) {
        return false;
    }
}

std::string loadFile(const std::string& path) {
    std::ifstream file(path, std::ios::binary);
    if (!file) {
        return "";
    }
    std::ostringstream contents;
    contents << file.rdbuf();
    return contents.str();
}

std::string handleSignIn(const HttpRequest& request) {
    std::string clientName = getLegacyQueryPayload(request.path);
    if (clientName.empty()) {
        clientName = getQueryValue(request.path, "name");
    }
    if (clientName.empty()) {
        clientName = "Peer";
    }

    int peerId = 0;
    std::string body;
    {
        std::lock_guard<std::mutex> lock(g_stateMutex);
        peerId = g_nextPeerId.fetch_add(1);
        g_peers[peerId] = Peer{peerId, clientName};
        g_peerMessages.try_emplace(peerId);
        body = buildPeerListLocked();
    }

    std::cout << "[sign_in] peer=" << peerId << " name=" << clientName << std::endl;
    return createHttpResponse(200, "OK", body, peerId);
}

std::string handleSignOut(const HttpRequest& request) {
    int peerId = 0;
    if (!parseIntStrict(getQueryValue(request.path, "peer_id"), peerId)) {
        return createErrorResponse(400, "Bad Request", "invalid peer_id");
    }

    {
        std::lock_guard<std::mutex> lock(g_stateMutex);
        g_peers.erase(peerId);
        g_peerMessages.erase(peerId);
    }

    std::cout << "[sign_out] peer=" << peerId << std::endl;
    return createHttpResponse(200, "OK", "");
}

std::string handleWait(const HttpRequest& request) {
    int peerId = 0;
    if (!parseIntStrict(getQueryValue(request.path, "peer_id"), peerId)) {
        return createErrorResponse(400, "Bad Request", "invalid peer_id");
    }

    std::string body;
    int pragmaPeerId = peerId;

    {
        std::lock_guard<std::mutex> lock(g_stateMutex);
        const auto peerIt = g_peers.find(peerId);
        if (peerIt == g_peers.end()) {
            return createErrorResponse(404, "Not Found", "peer not found");
        }

        auto& queue = g_peerMessages[peerId];
        if (!queue.empty()) {
            const Message message = queue.front();
            queue.erase(queue.begin());
            pragmaPeerId = message.fromPeerId;
            body = message.content;
            std::cout << "[deliver] from=" << message.fromPeerId << " to=" << peerId
                      << " bytes=" << message.content.size() << std::endl;
        } else {
            body = buildPeerListLocked();
        }
    }

    return createHttpResponse(200, "OK", body, pragmaPeerId);
}

std::string handleMessage(const HttpRequest& request) {
    int fromPeerId = 0;
    int toPeerId = 0;
    if (!parseIntStrict(getQueryValue(request.path, "peer_id"), fromPeerId) ||
        !parseIntStrict(getQueryValue(request.path, "to"), toPeerId)) {
        return createErrorResponse(400, "Bad Request", "invalid peer_id or to");
    }

    {
        std::lock_guard<std::mutex> lock(g_stateMutex);
        if (g_peers.find(fromPeerId) == g_peers.end()) {
            return createErrorResponse(404, "Not Found", "sender peer not found");
        }
        if (g_peers.find(toPeerId) == g_peers.end()) {
            return createErrorResponse(404, "Not Found", "target peer not found");
        }

        g_peerMessages[toPeerId].push_back(Message{fromPeerId, request.body});
    }

    std::cout << "[message] from=" << fromPeerId << " to=" << toPeerId
              << " bytes=" << request.body.size() << std::endl;
    return createHttpResponse(200, "OK", "");
}

std::string handleRootPage() {
    const std::string html =
        "<html><body><h1>WebRTC Signaling Server Running</h1>"
        "<p>Port: 8888</p><p>Client page: /webrtc_client.html</p></body></html>";
    return createHttpResponse(200, "OK", html, -1, "text/html; charset=utf-8");
}

std::string handleClientPage() {
    const std::string html = loadFile("./webrtc_client.html");
    if (html.empty()) {
        return createErrorResponse(404, "Not Found", "webrtc_client.html not found");
    }
    return createHttpResponse(200, "OK", html, -1, "text/html; charset=utf-8");
}

std::string routeRequest(const HttpRequest& request) {
    if (request.method == "OPTIONS") {
        return createHttpResponse(200, "OK", "");
    }

    if (request.path.rfind("/sign_in?", 0) == 0 || request.path == "/sign_in") {
        return handleSignIn(request);
    }
    if (request.path.rfind("/sign_out?", 0) == 0) {
        return handleSignOut(request);
    }
    if (request.path.rfind("/wait?", 0) == 0) {
        return handleWait(request);
    }
    if (request.path.rfind("/message?", 0) == 0) {
        return handleMessage(request);
    }
    if (request.path == "/" || request.path.empty()) {
        return handleRootPage();
    }
    if (request.path == "/webrtc_client.html") {
        return handleClientPage();
    }

    return createErrorResponse(404, "Not Found", "unknown path");
}

void closeSocketQuietly(SOCKET socket) {
    if (socket == INVALID_SOCKET) {
        return;
    }
#ifndef _WIN32
    shutdown(socket, SHUT_RDWR);
#endif
    close(socket);
}

void handleClient(SOCKET clientSocket) {
    configureClientSocket(clientSocket);

    HttpRequest request;
    std::string errorMessage;
    std::string response;

    if (!readHttpRequest(clientSocket, request, errorMessage)) {
        response = createErrorResponse(400, "Bad Request", errorMessage);
    } else {
        response = routeRequest(request);
    }

    if (!sendAll(clientSocket, response)) {
        std::cerr << "[socket] failed to send response" << std::endl;
    }

    closeSocketQuietly(clientSocket);
}

void handleSignal(int) {
    g_running.store(false);
}

}  // namespace

int main(int argc, char* argv[]) {
    int port = kDefaultPort;
    for (int i = 1; i < argc; ++i) {
        if (std::string(argv[i]) == "--port" && i + 1 < argc) {
            port = std::atoi(argv[++i]);
        }
    }

#ifdef _WIN32
    WSADATA wsaData;
    if (WSAStartup(MAKEWORD(2, 2), &wsaData) != 0) {
        std::cerr << "failed to initialize Winsock" << std::endl;
        return 1;
    }
#endif

    std::signal(SIGINT, handleSignal);
#ifdef SIGTERM
    std::signal(SIGTERM, handleSignal);
#endif

    SOCKET serverSocket = socket(AF_INET, SOCK_STREAM, IPPROTO_TCP);
    if (serverSocket == INVALID_SOCKET) {
        std::cerr << "failed to create socket" << std::endl;
        return 1;
    }

    int reuseAddr = 1;
    setsockopt(serverSocket, SOL_SOCKET, SO_REUSEADDR, reinterpret_cast<const char*>(&reuseAddr), sizeof(reuseAddr));

    sockaddr_in serverAddr {};
    serverAddr.sin_family = AF_INET;
    serverAddr.sin_addr.s_addr = htonl(INADDR_ANY);
    serverAddr.sin_port = htons(static_cast<uint16_t>(port));

    if (bind(serverSocket, reinterpret_cast<sockaddr*>(&serverAddr), sizeof(serverAddr)) == SOCKET_ERROR) {
        std::cerr << "failed to bind port " << port << std::endl;
        closeSocketQuietly(serverSocket);
        return 1;
    }

    if (listen(serverSocket, SOMAXCONN) == SOCKET_ERROR) {
        std::cerr << "failed to listen on port " << port << std::endl;
        closeSocketQuietly(serverSocket);
        return 1;
    }

    std::cout << "========================================" << std::endl;
    std::cout << "WebRTC signaling server started" << std::endl;
    std::cout << "Port: " << port << std::endl;
    std::cout << "Client page: http://127.0.0.1:" << port << "/webrtc_client.html" << std::endl;
    std::cout << "Press Ctrl+C to stop" << std::endl;
    std::cout << "========================================" << std::endl;

    while (g_running.load()) {
        fd_set readfds;
        FD_ZERO(&readfds);
        FD_SET(serverSocket, &readfds);

        timeval timeout{};
        timeout.tv_sec = 1;
        timeout.tv_usec = 0;

        const int selectResult = select(static_cast<int>(serverSocket) + 1, &readfds, nullptr, nullptr, &timeout);

        if (selectResult < 0) {
            if (!g_running.load()) {
                break;
            }
            continue;
        }

        if (selectResult == 0) {
            continue;
        }

        if (FD_ISSET(serverSocket, &readfds)) {
            sockaddr_in clientAddr {};
            socklen_t clientLen = sizeof(clientAddr);
            SOCKET clientSocket = accept(serverSocket, reinterpret_cast<sockaddr*>(&clientAddr), &clientLen);

            if (clientSocket == INVALID_SOCKET) {
                continue;
            }

            std::thread(handleClient, clientSocket).detach();
        }
    }

    closeSocketQuietly(serverSocket);

#ifdef _WIN32
    WSACleanup();
#endif

    return 0;
}
