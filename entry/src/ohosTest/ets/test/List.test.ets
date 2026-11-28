import remoteAgentTest, { remoteAgentIntegrationTest } from './RemoteAgent.test';

export default function testsuite() {
  remoteAgentTest();
  remoteAgentIntegrationTest();
}
