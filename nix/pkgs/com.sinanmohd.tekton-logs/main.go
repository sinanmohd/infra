// Command tekton-logs serves the logs of pods from VictoriaLogs in the format
// the external-logs option of the Tekton dashboard expects. The dashboard
// falls back to it when the pod of a run is gone.
package main

import (
	"bufio"
	"context"
	"encoding/json"
	"errors"
	"flag"
	"fmt"
	"io"
	"log/slog"
	"net/http"
	"net/url"
	"os"
	"os/signal"
	"slices"
	"strings"
	"syscall"
	"time"

	"k8s.io/apimachinery/pkg/util/validation"
)

type entry struct {
	Time string `json:"_time"`
	Msg  string `json:"_msg"`
}

type server struct {
	victoriaLogs *url.URL
	client       *http.Client
}

func (s *server) handler() http.Handler {
	mux := http.NewServeMux()
	mux.HandleFunc("GET /healthz", func(http.ResponseWriter, *http.Request) {})
	mux.HandleFunc("GET /logs/{namespace}/{pod}/{container}", s.logs)
	return mux
}

func (s *server) logs(w http.ResponseWriter, r *http.Request) {
	namespace := r.PathValue("namespace")
	pod := r.PathValue("pod")
	container := r.PathValue("container")
	invalid := slices.Concat(
		validation.IsDNS1123Label(namespace),
		validation.IsDNS1123Subdomain(pod),
		validation.IsDNS1123Label(container),
	)
	if len(invalid) > 0 {
		http.Error(w, strings.Join(invalid, "\n"), http.StatusBadRequest)
		return
	}

	body, err := s.query(r.Context(), namespace, pod, container)
	if err != nil {
		slog.Error("query failed", "pod", pod, "error", err)
		http.Error(w, "VictoriaLogs query failed", http.StatusBadGateway)
		return
	}
	defer body.Close() //nolint:errcheck

	lines := json.NewDecoder(body)
	var line entry
	err = lines.Decode(&line)
	if errors.Is(err, io.EOF) {
		http.Error(w, "no logs of this container", http.StatusNotFound)
		return
	}
	if err != nil {
		slog.Error("invalid answer", "pod", pod, "error", err)
		http.Error(w, "invalid VictoriaLogs answer", http.StatusBadGateway)
		return
	}

	w.Header().Set("Content-Type", "text/plain; charset=utf-8")
	timestamps := r.URL.Query().Get("timestamps") == "true"
	out := bufio.NewWriter(w)
	for err == nil {
		if timestamps {
			_, _ = out.WriteString(line.Time + " ")
		}
		if _, err := out.WriteString(line.Msg + "\n"); err != nil {
			return
		}
		line = entry{}
		err = lines.Decode(&line)
	}
	if !errors.Is(err, io.EOF) {
		// NOTE: the status is already sent, breaking the connection is what
		// keeps a partial log from looking complete
		slog.Error("log cut off", "pod", pod, "error", err)
		panic(http.ErrAbortHandler)
	}
	_ = out.Flush()
}

func (s *server) query(
	ctx context.Context, namespace, pod, container string,
) (io.ReadCloser, error) {
	query := fmt.Sprintf(
		`{"kubernetes.pod_namespace"=%q,"kubernetes.pod_name"=%q,`+
			`"kubernetes.container_name"=%q}`+
			` | sort by (_time) | fields _time, _msg`,
		namespace, pod, container,
	)
	req, err := http.NewRequestWithContext(
		ctx, http.MethodPost,
		s.victoriaLogs.JoinPath("select/logsql/query").String(),
		strings.NewReader(url.Values{"query": {query}}.Encode()),
	)
	if err != nil {
		return nil, err
	}
	req.Header.Set("Content-Type", "application/x-www-form-urlencoded")

	res, err := s.client.Do(req)
	if err != nil {
		return nil, err
	}
	if res.StatusCode != http.StatusOK {
		defer res.Body.Close() //nolint:errcheck // read only, nothing to flush
		msg, _ := io.ReadAll(io.LimitReader(res.Body, 1024))
		return nil, fmt.Errorf("%s: %s", res.Status, msg)
	}
	return res.Body, nil
}

func run(ctx context.Context, listen string, s *server) error {
	srv := &http.Server{
		Addr:              listen,
		Handler:           s.handler(),
		ReadHeaderTimeout: 10 * time.Second,
	}

	failed := make(chan error, 1)
	go func() {
		failed <- srv.ListenAndServe()
	}()

	select {
	case err := <-failed:
		return err
	case <-ctx.Done():
	}
	ctx, cancel := context.WithTimeout(context.Background(), 10*time.Second)
	defer cancel()
	return srv.Shutdown(ctx)
}

func main() {
	listen := flag.String("listen", ":8080", "address to listen on")
	victoriaLogsFlag := flag.String(
		"victorialogs-url", "http://localhost:9428", "base URL of VictoriaLogs",
	)
	flag.Parse()

	victoriaLogs, err := url.Parse(*victoriaLogsFlag)
	if err != nil {
		slog.Error("invalid -victorialogs-url", "error", err)
		os.Exit(1)
	}

	ctx, stop := signal.NotifyContext(
		context.Background(), os.Interrupt, syscall.SIGTERM,
	)
	defer stop()

	s := &server{
		victoriaLogs: victoriaLogs,
		client:       &http.Client{},
	}
	if err := run(ctx, *listen, s); err != nil {
		slog.Error("server failed", "error", err)
		os.Exit(1)
	}
}
