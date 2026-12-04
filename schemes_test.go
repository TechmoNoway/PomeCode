package main

import (
	"context"
	"encoding/json"
	"io"
	"reflect"
	"strings"
	"testing"
)

func TestParseXcodeSchemes(t *testing.T) {
	tests := []struct {
		name   string
		output string
		want   []string
	}{
		{
			name:   "project schemes sorted and distinct",
			output: `{"project":{"schemes":["Production","App Staging","Production","", "  "]}}`,
			want:   []string{"App Staging", "Production"},
		},
		{
			name: "workspace schemes after resolved packages output",
			output: "Resolve Package Graph\r\n\r\nResolved source packages:\r\n  package: 1.0.0\r\n\r\n" +
				"  {\n  \"workspace\" : {\"name\": \"Scheme Sources\", \"schemes\": [\"App Beta\", \"App A\"]}\n}",
			want: []string{"App A", "App Beta"},
		},
		{
			name:   "empty results are a JSON array",
			output: `{"project":{"name":"Sample","schemes":[]}}`,
			want:   []string{},
		},
		{
			name:   "no schemes field is empty",
			output: `{"workspace":{"name":"Empty"}}`,
			want:   []string{},
		},
	}
	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			got, err := parseXcodeSchemes([]byte(tt.output))
			if err != nil || !reflect.DeepEqual(got, tt.want) {
				t.Fatalf("parseXcodeSchemes returned %#v, %v, want %#v", got, err, tt.want)
			}
			if len(tt.want) == 0 {
				wire, err := json.Marshal(got)
				if err != nil || string(wire) != "[]" {
					t.Fatalf("empty scheme list serialized as %s, %v", wire, err)
				}
			}
		})
	}
}

func TestInvalidXcodeSchemesAreNotEmptyResults(t *testing.T) {
	for _, output := range []string{
		"xcodebuild: error: project missing", `{}`, `{"project":{"schemes":[42]}}`,
	} {
		if _, err := parseXcodeSchemes([]byte(output)); err == nil {
			t.Errorf("accepted invalid Xcode output %q", output)
		}
	}
}

func TestSchemesRequiresOneNativeTarget(t *testing.T) {
	app := cli{out: io.Discard, log: io.Discard}
	for _, args := range [][]string{
		{}, {"--project", "App.xcodeproj", "--workspace", "App.xcworkspace"}, {"unexpected"},
	} {
		err := app.schemes(context.Background(), args)
		if err == nil || !strings.Contains(err.Error(), "exactly one of --project or --workspace") {
			t.Errorf("schemes %v returned %v", args, err)
		}
	}
}

func TestFlavorRequiresFlutter(t *testing.T) {
	app := cli{out: io.Discard, log: io.Discard}
	for _, action := range []string{"build", "run"} {
		err := app.build(context.Background(), action, []string{"--flavor", "staging"})
		if err == nil || err.Error() != "--flavor requires --flutter" {
			t.Errorf("%s returned %v", action, err)
		}
	}
}
