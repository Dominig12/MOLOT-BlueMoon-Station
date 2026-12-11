import { useBackend } from '../backend';
import { Box, Button, NoticeBox } from '../components';
import { NtosWindow } from '../layouts';

export const NtosNetdm = () => {
  const { act, data } = useBackend();
  const available = !!data.available;

  return (
    <NtosWindow title="Сеть станции" width={340} height={170}>
      <NtosWindow.Content>
        {available ? (
          <Box color="label" mb={1}>
            Карта узлов, сервисы и терминал
          </Box>
        ) : (
          <NoticeBox role="status">
            Это устройство сейчас не может открыть сеть.
          </NoticeBox>
        )}
        <Button
          as="button"
          type="button"
          fluid
          icon="network-wired"
          content="Открыть сеть"
          disabled={!available}
          aria-disabled={!available}
          onClick={() => act('open_space')}
        />
      </NtosWindow.Content>
    </NtosWindow>
  );
};
