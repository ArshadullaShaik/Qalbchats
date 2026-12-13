const path = require('node:path');
const { readFileSync } = require('node:fs');
const {
  App, Stack, CfnOutput, Duration, aws_cognito: cognito, aws_lambda: lambda,
  aws_dynamodb: dynamo, aws_appsync: appsync, aws_apigatewayv2: gateway,
  aws_lambda_nodejs: node, aws_apigatewayv2_authorizers: auth,
  aws_apigatewayv2_integrations: integrations,
} = require('aws-cdk-lib');

function createStack(app) {
  const stack = new Stack(app, 'QalbDev');
  const pool = new cognito.UserPool(stack, 'Accounts', { selfSignUpEnabled: false });
  const client = pool.addClient('Mobile', {
    generateSecret: false,
    disableOAuth: true,
    preventUserExistenceErrors: true,
    authFlows: { userSrp: true },
    accessTokenValidity: Duration.minutes(15),
  });
  const table = new dynamo.Table(stack, 'Mailbox', {
    partitionKey: { name: 'pk', type: dynamo.AttributeType.STRING },
    sortKey: { name: 'sk', type: dynamo.AttributeType.STRING },
    billingMode: dynamo.BillingMode.PAY_PER_REQUEST,
    timeToLiveAttribute: 'expiresAt',
  });

  const { IAM, USER_POOL } = appsync.AppSyncAuthorizationType;
  const events = new appsync.EventApi(stack, 'Notifications', {
    apiName: 'QalbDev',
    authorizationConfig: {
      authProviders: [
        { authorizationType: IAM },
        {
          authorizationType: USER_POOL,
          cognitoConfig: { userPool: pool, appIdClientRegex: `^${client.userPoolClientId}$` },
        },
      ],
      connectionAuthModeTypes: [USER_POOL],
      defaultPublishAuthModeTypes: [IAM],
      defaultSubscribeAuthModeTypes: [USER_POOL],
    },
  });
  const inbox = events.addChannelNamespace('inbox', {
    code: appsync.Code.fromInline(readFileSync(path.join(__dirname, 'subscribe.mjs'), 'utf8')),
  });
  const handler = new node.NodejsFunction(stack, 'Chat', {
    runtime: lambda.Runtime.NODEJS_24_X,
    entry: path.join(__dirname, 'handler.js'),
    depsLockFilePath: path.join(__dirname, 'package-lock.json'),
    bundling: { externalModules: [], minify: true },
    timeout: Duration.seconds(10),
    environment: { TABLE: table.tableName, EVENTS_HOST: events.httpDns },
  });
  table.grant(handler, 'dynamodb:GetItem', 'dynamodb:Query', 'dynamodb:PutItem', 'dynamodb:ConditionCheckItem');
  inbox.grantPublish(handler);

  const api = new gateway.HttpApi(stack, 'Http', {
    defaultAuthorizer: new auth.HttpUserPoolAuthorizer('Members', pool, { userPoolClients: [client] }),
    defaultAuthorizationScopes: ['aws.cognito.signin.user.admin'],
  });
  api.defaultStage.node.defaultChild.defaultRouteSettings = {
    throttlingBurstLimit: 20, throttlingRateLimit: 10,
  };
  const integration = new integrations.HttpLambdaIntegration('Chat', handler);
  for (const route of ['GET /contacts', 'GET /inbox', 'POST /invite', 'POST /accept', 'POST /block', 'POST /messages']) {
    const [method, path] = route.split(' ');
    api.addRoutes({ methods: [method], path, integration });
  }
  new CfnOutput(stack, 'PoolId', { value: pool.userPoolId });
  new CfnOutput(stack, 'ClientId', { value: client.userPoolClientId });
  new CfnOutput(stack, 'ApiUrl', { value: api.apiEndpoint });
  new CfnOutput(stack, 'EventsHttp', { value: events.httpDns });
  new CfnOutput(stack, 'EventsRealtime', { value: events.realtimeDns });
  return stack;
}

if (require.main === module) {
  const app = new App({ outdir: path.join(__dirname, 'cdk.out') });
  createStack(app);
  app.synth();
}

module.exports = { createStack };
