package s3api

import (
	"fmt"
	"io"
	"math/rand/v2"
	"net/http"
	"path/filepath"
	"strings"
	"time"

	"github.com/seaweedfs/seaweedfs/weed/glog"
	"github.com/seaweedfs/seaweedfs/weed/pb/filer_pb"
	"github.com/seaweedfs/seaweedfs/weed/s3api/s3err"
)

// proxyImageToVolumeServer handles image processing requests by proxying to volume server
// This enables on-the-fly image resizing and cropping via S3 API
func (s3a *S3ApiServer) proxyImageToVolumeServer(w http.ResponseWriter, r *http.Request, fileId string, object string, entry *filer_pb.Entry) {
	// Get volume server URLs for this file ID
	urlStrings, err := s3a.filerClient.GetLookupFileIdFunction()(r.Context(), fileId)
	if err != nil {
		glog.Errorf("proxyImageToVolumeServer: failed to locate %s: %v", fileId, err)
		s3err.WriteErrorResponse(w, r, s3err.ErrInternalError)
		return
	}

	if len(urlStrings) == 0 {
		glog.Errorf("proxyImageToVolumeServer: no volume servers found for %s", fileId)
		s3err.WriteErrorResponse(w, r, s3err.ErrNoSuchKey)
		return
	}

	// Choose a random volume server from the available ones
	targetURL := urlStrings[rand.IntN(len(urlStrings))]

	// Add file extension to the fileId for proper file type detection
	// Volume Server expects format like: /vid,fid.ext (e.g., /1,010f0b162f.png)
	ext := filepath.Ext(object)
	if ext != "" {
		targetURL += ext
	}

	// Preserve query parameters for image processing (width, height, crop, etc.)
	query := r.URL.Query()
	// Remove S3-specific parameters that shouldn't be forwarded to volume server
	query.Del("versionId")
	query.Del("partNumber")
	query.Del("PartNumber")

	if encoded := query.Encode(); encoded != "" {
		targetURL += "?" + encoded
	}

	glog.V(2).Infof("proxyImageToVolumeServer: proxying to %s for %s", targetURL, object)

	// Create proxy request
	proxyReq, err := http.NewRequest(r.Method, targetURL, nil)
	if err != nil {
		glog.Errorf("proxyImageToVolumeServer: failed to create request to %s: %v", targetURL, err)
		s3err.WriteErrorResponse(w, r, s3err.ErrInternalError)
		return
	}

	// Forward important headers
	proxyReq.Header.Set("Range", r.Header.Get("Range"))
	proxyReq.Header.Set("If-Modified-Since", r.Header.Get("If-Modified-Since"))
	proxyReq.Header.Set("If-Unmodified-Since", r.Header.Get("If-Unmodified-Since"))
	proxyReq.Header.Set("If-Match", r.Header.Get("If-Match"))
	proxyReq.Header.Set("If-None-Match", r.Header.Get("If-None-Match"))

	// Execute the proxy request
	client := &http.Client{}
	resp, err := client.Do(proxyReq)
	if err != nil {
		glog.Errorf("proxyImageToVolumeServer: failed to proxy to %s: %v", targetURL, err)
		s3err.WriteErrorResponse(w, r, s3err.ErrInternalError)
		return
	}
	defer resp.Body.Close()

	// Check volume server response
	if resp.StatusCode != http.StatusOK && resp.StatusCode != http.StatusPartialContent {
		glog.Errorf("proxyImageToVolumeServer: volume server returned status %d for %s", resp.StatusCode, targetURL)
		// Pass through the error from volume server
		w.WriteHeader(resp.StatusCode)
		io.Copy(w, resp.Body)
		return
	}

	// Set S3 response headers
	if entry.Attributes != nil {
		// Content-Type
		if mimeType := entry.Attributes.Mime; mimeType != "" {
			w.Header().Set("Content-Type", mimeType)
		}

		// Content-Length
		if resp.ContentLength > 0 {
			w.Header().Set("Content-Length", fmt.Sprintf("%d", resp.ContentLength))
		}

		// Last-Modified
		if entry.Attributes.Mtime > 0 {
			lastModified := time.Unix(entry.Attributes.Mtime, int64(entry.Attributes.MtimeNs))
			w.Header().Set("Last-Modified", lastModified.UTC().Format(http.TimeFormat))
		}

		// ETag
		if len(entry.Attributes.Md5) > 0 {
			etag := fmt.Sprintf("\"%x\"", entry.Attributes.Md5)
			w.Header().Set("ETag", etag)
		}
	}

	// Set custom metadata headers from extended attributes
	if entry.Extended != nil {
		for k, v := range entry.Extended {
			if strings.HasPrefix(k, "x-amz-meta-") {
				w.Header().Set(k, string(v))
			}
		}
	}

	// Set CORS headers if present in volume server response
	for _, corsHeader := range []string{
		"Access-Control-Allow-Origin",
		"Access-Control-Allow-Methods",
		"Access-Control-Allow-Headers",
		"Access-Control-Expose-Headers",
		"Access-Control-Max-Age",
	} {
		if value := resp.Header.Get(corsHeader); value != "" {
			w.Header().Set(corsHeader, value)
		}
	}

	// Write status code
	w.WriteHeader(resp.StatusCode)

	// Stream the response body
	_, err = io.Copy(w, resp.Body)
	if err != nil {
		glog.Errorf("proxyImageToVolumeServer: failed to stream response for %s: %v", object, err)
		// Note: We can't write error response here as we already started writing data
	}
}