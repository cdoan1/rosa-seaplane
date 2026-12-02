package main

// Types mirroring the API Gateway REQUEST authorizer event/response payloads.
// Defined locally (rather than via aws-lambda-go/events) to keep the test
// surface simple; shapes are wire-compatible.

// authorizerRequest is the REQUEST-type Lambda authorizer event.
// See https://docs.aws.amazon.com/apigateway/latest/developerguide/api-gateway-lambda-authorizer-input.html
type authorizerRequest struct {
	Type                  string            `json:"type"`
	AuthorizationToken    string            `json:"authorizationToken,omitempty"` // TOKEN-type only
	MethodArn             string            `json:"methodArn"`
	Resource              string            `json:"resource"`
	Path                  string            `json:"path"`
	HTTPMethod            string            `json:"httpMethod"`
	Headers               map[string]string `json:"headers"`
	QueryStringParameters map[string]string `json:"queryStringParameters"`
	PathParameters        map[string]string `json:"pathParameters"`
	RequestContext        struct {
		AccountID string `json:"accountId"`
		APIID     string `json:"apiId"`
	} `json:"requestContext"`
}

// authorizerResponse is the Lambda authorizer output: an IAM policy plus the
// context object whose keys become $context.authorizer.* in the integration.
type authorizerResponse struct {
	PrincipalID        string         `json:"principalId"`
	PolicyDocument     policyDocument `json:"policyDocument"`
	Context            map[string]any `json:"context,omitempty"`
	UsageIdentifierKey string         `json:"usageIdentifierKey,omitempty"`
}

type policyDocument struct {
	Version   string      `json:"Version"`
	Statement []statement `json:"Statement"`
}

type statement struct {
	Effect   string `json:"Effect"`
	Action   string `json:"Action"`
	Resource string `json:"Resource"`
}

const (
	effectAllow = "Allow"
	effectDeny  = "Deny"
)

// allow builds an Allow policy on the method ARN, forwarding the identity
// in the authorizer context.
func allow(methodArn string, id *identity) *authorizerResponse {
	return &authorizerResponse{
		PrincipalID: id.userID,
		PolicyDocument: policyDocument{
			Version:   "2012-10-17",
			Statement: []statement{{Effect: effectAllow, Action: "execute-api:Invoke", Resource: methodArn}},
		},
		Context: map[string]any{
			ctxInstallerRoleARN: id.installerRoleARN,
			ctxOrgID:            id.orgID,
			ctxUserID:           id.userID,
		},
	}
}

// deny builds a Deny policy on the method ARN. API Gateway maps Deny to 403.
func deny(methodArn string) *authorizerResponse {
	return &authorizerResponse{
		PrincipalID: "denied",
		PolicyDocument: policyDocument{
			Version:   "2012-10-17",
			Statement: []statement{{Effect: effectDeny, Action: "execute-api:Invoke", Resource: methodArn}},
		},
	}
}
