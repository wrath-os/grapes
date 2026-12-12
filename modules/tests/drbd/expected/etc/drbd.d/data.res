resource data {
  device /dev/drbd0;
  disk /dev/vdb;
  meta-disk internal;
  on replica {
    node-id 0;
    address 10.0.2.15:7789;
  }
}
